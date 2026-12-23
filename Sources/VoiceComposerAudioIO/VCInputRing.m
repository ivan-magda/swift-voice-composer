#import "VCInputRing.h"

#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifndef CA_REALTIME_API
#define CA_REALTIME_API
#endif

_Static_assert(ATOMIC_INT_LOCK_FREE == 2 && ATOMIC_LLONG_LOCK_FREE == 2,
               "Audio callback counters require lock-free atomics");

enum { VCPacketCapacity = 1 << 10, VCSmallestPageSize = 4096 };

// Bits of VCStorage.flags. An open ring with no callback in flight has none of them set.
enum {
  VCWriting = 1 << 0,
  VCClosed = 1 << 1,
  VCOverflow = 1 << 2, // Set together with VCClosed when the reader falls behind.
  VCInvalid = 1 << 3   // Set together with VCClosed when the input is unusable.
};

// Single-producer, single-consumer ring. The counters only grow. Taken modulo the capacity,
// they give positions in the arrays.
//
// The producer publishes a packet only after both its timestamp and samples are in place.
// The reader releases its slots only after copying out the entire packet.
typedef struct {
  _Atomic uint32_t flags;
  _Atomic uint64_t published;      // Packets written by the producer.
  _Atomic uint64_t consumed;       // Packets read by the consumer.
  _Atomic uint64_t releasedFrames; // Frames freed by the consumer.
  uint64_t writtenFrames;          // Frames written. Only the producer uses this count.
  uint32_t channels;

  VCInputPacket packets[VCPacketCapacity];
  float samples[VCInputFrameCapacity];
} VCStorage;

#pragma mark - Audio thread

static bool hasRoom(VCStorage *ring, uint64_t published, uint32_t count) CA_REALTIME_API {
  const uint64_t consumed = atomic_load_explicit(&ring->consumed, memory_order_acquire);
  const uint64_t released = atomic_load_explicit(&ring->releasedFrames, memory_order_acquire);

  const uint64_t unreadPackets = published - consumed;
  const uint64_t unreadFrames = ring->writtenFrames - released;

  return unreadPackets < VCPacketCapacity && unreadFrames + count <= VCInputFrameCapacity;
}

static bool hasHostTime(const AudioTimeStamp *time) CA_REALTIME_API {
  return (time->mFlags & kAudioTimeStampHostTimeValid) && time->mHostTime;
}

// Every buffer must hold all the frames, and together they must have the expected channels.
static bool hasExpectedLayout(const AudioBufferList *input, uint32_t count,
                              uint32_t expectedChannels) CA_REALTIME_API {
  uint64_t channels = 0;

  for (uint32_t i = 0; i < input->mNumberBuffers; ++i) {
    const AudioBuffer *buffer = &input->mBuffers[i];
    if (!buffer->mData || !buffer->mNumberChannels) {
      return false;
    }

    const uint32_t availableSamples = buffer->mDataByteSize / sizeof(float);
    if (count > availableSamples / buffer->mNumberChannels) {
      return false;
    }

    channels += buffer->mNumberChannels;
  }

  return channels != 0 && channels == expectedChannels;
}

// Interleaved input keeps several channels in one buffer. Planar input has a buffer for each.
static float mixFrame(const AudioBufferList *input, uint32_t frame,
                      uint32_t totalChannels) CA_REALTIME_API {
  float sum = 0;

  for (uint32_t i = 0; i < input->mNumberBuffers; ++i) {
    const AudioBuffer *buffer = &input->mBuffers[i];
    const float *samples = buffer->mData;
    const uint32_t channels = buffer->mNumberChannels;

    for (uint32_t channel = 0; channel < channels; ++channel) {
      sum += samples[frame * channels + channel];
    }
  }

  return sum / (float)totalChannels;
}

// Returns 0, or the flag that explains why the packet was refused.
static uint32_t writePacket(VCStorage *ring, const AudioTimeStamp *time, uint32_t count,
                            const AudioBufferList *input) CA_REALTIME_API {
  // Only this thread changes the count, so it needs no ordering to read it back.
  const uint64_t published = atomic_load_explicit(&ring->published, memory_order_relaxed);

  if (!hasRoom(ring, published, count)) {
    return VCOverflow;
  }

  if (!hasHostTime(time) || !hasExpectedLayout(input, count, ring->channels)) {
    return VCInvalid;
  }

  for (uint32_t frame = 0; frame < count; ++frame) {
    const uint64_t position = (ring->writtenFrames + frame) % VCInputFrameCapacity;
    ring->samples[position] = mixFrame(input, frame, ring->channels);
  }

  VCInputPacket *packet = &ring->packets[published % VCPacketCapacity];
  packet->status = VCInputStatusSamples;
  packet->hostTime = time->mHostTime;
  packet->frames = count;
  packet->hasSampleTime = (time->mFlags & kAudioTimeStampSampleTimeValid) != 0;
  packet->sampleTime = packet->hasSampleTime ? time->mSampleTime : 0;

  ring->writtenFrames += count;
  atomic_store_explicit(&ring->published, published + 1, memory_order_release);
  return 0;
}

// Claims an open producer slot atomically with respect to -close. Late callbacks
// must not turn a finished stream back into a waiting stream, even transiently.
static bool beginWriting(VCStorage *ring) CA_REALTIME_API {
  uint32_t idle = 0;
  return atomic_compare_exchange_strong_explicit(&ring->flags, &idle, VCWriting,
                                                 memory_order_acq_rel, memory_order_relaxed);
}

static OSStatus receive(VCStorage *ring, const AudioTimeStamp *time, uint32_t count,
                        const AudioBufferList *input) CA_REALTIME_API {
  if (count == 0 || !beginWriting(ring)) {
    return noErr;
  }

  const uint32_t failure = writePacket(ring, time, count, input);
  if (failure) {
    atomic_fetch_or_explicit(&ring->flags, VCClosed | failure, memory_order_release);
  }

  atomic_fetch_and_explicit(&ring->flags, ~VCWriting, memory_order_release);
  return noErr;
}

#pragma mark - Reader

static VCInputStatus statusWhenEmpty(uint32_t flags) {
  // A callback that is still writing can publish one more packet after the ring is closed.
  if (!(flags & VCClosed) || (flags & VCWriting)) {
    return VCInputStatusWaiting;
  }
  if (flags & VCOverflow) {
    return VCInputStatusOverflow;
  }
  if (flags & VCInvalid) {
    return VCInputStatusInvalid;
  }
  return VCInputStatusFinished;
}

// A packet that crosses the end of the array continues at its beginning.
static void copySamples(const VCStorage *ring, uint64_t firstFrame, uint32_t count, float *output) {
  const uint32_t start = firstFrame % VCInputFrameCapacity;
  const uint32_t head = MIN(VCInputFrameCapacity - start, count);
  const uint32_t tail = count - head;

  memcpy(output, ring->samples + start, head * sizeof(float));
  if (tail > 0) {
    memcpy(output + head, ring->samples, tail * sizeof(float));
  }
}

#pragma mark - Ring

// Touch the backing pages before the audio thread can see them.
static void touchPages(VCStorage *ring) {
  volatile unsigned char *bytes = (volatile unsigned char *)ring;
  for (size_t offset = 0; offset < sizeof(*ring); offset += VCSmallestPageSize) {
    bytes[offset] = 0;
  }
}

@implementation VCInputRing {
  VCStorage _ring;
}

- (instancetype)initWithChannelCount:(uint32_t)channelCount {
  self = [super init];
  if (self) {
    touchPages(&_ring);
    atomic_init(&_ring.flags, 0);
    atomic_init(&_ring.published, 0);
    atomic_init(&_ring.consumed, 0);
    atomic_init(&_ring.releasedFrames, 0);
    _ring.channels = channelCount;
  }
  return self;
}

// Each copied block retains its storage. The callback itself calls only C code.
- (AVAudioSinkNode *)makeSinkNode {
#if defined(__IPHONE_27_0) || defined(__MAC_27_0)
  if (@available(iOS 27, macOS 27, macCatalyst 27, *)) {
    return [[AVAudioSinkNode alloc]
        initWithRealtimeSafeReceiverBlock:^OSStatus(const AudioTimeStamp *time, uint32_t count,
                                                    const AudioBufferList *input) CA_REALTIME_API {
          return receive(&self->_ring, time, count, input);
        }];
  }
#endif

  return [[AVAudioSinkNode alloc] initWithReceiverBlock:self.receiver];
}

- (AVAudioSinkNodeReceiverBlock)receiver {
  return ^OSStatus(const AudioTimeStamp *time, uint32_t count, const AudioBufferList *input) {
    return receive(&self->_ring, time, count, input);
  };
}

- (void)close {
  atomic_fetch_or_explicit(&_ring.flags, VCClosed, memory_order_acq_rel);
}

- (VCInputPacket)readInto:(float *)output capacity:(uint32_t)capacity {
  // The flags come first. If they say that writing is over, the count is already final.
  const uint32_t flags = atomic_load_explicit(&_ring.flags, memory_order_acquire);
  const uint64_t published = atomic_load_explicit(&_ring.published, memory_order_acquire);
  const uint64_t consumed = atomic_load_explicit(&_ring.consumed, memory_order_relaxed);

  if (consumed == published) {
    return (VCInputPacket){.status = statusWhenEmpty(flags)};
  }

  const VCInputPacket packet = _ring.packets[consumed % VCPacketCapacity];
  if (packet.frames > capacity) {
    return (VCInputPacket){.status = VCInputStatusInvalid};
  }

  const uint64_t released = atomic_load_explicit(&_ring.releasedFrames, memory_order_relaxed);
  copySamples(&_ring, released, packet.frames, output);

  atomic_store_explicit(&_ring.releasedFrames, released + packet.frames, memory_order_release);
  atomic_store_explicit(&_ring.consumed, consumed + 1, memory_order_release);
  return packet;
}

@end
