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

enum {
  VCPacketCapacity = 1 << 10,
  VCWriting = 1 << 0,
  VCClosed = 1 << 1,
  VCOverflow = 1 << 2,
  VCInvalid = 1 << 3
};

// The producer publishes a packet only after both its timestamp and samples are in place.
// The reader releases its slots only after copying out the entire packet.
typedef struct {
  _Atomic uint32_t flags;
  _Atomic uint64_t published;
  _Atomic uint64_t consumed;
  _Atomic uint64_t releasedFrames;
  uint64_t writtenFrames;
  uint32_t channels;

  VCInputPacket packets[VCPacketCapacity];
  float samples[VCInputFrameCapacity];
} VCStorage;

static uint32_t writePacket(VCStorage *ring, const AudioTimeStamp *time, uint32_t count,
                            const AudioBufferList *input) CA_REALTIME_API {
  const uint64_t write = atomic_load_explicit(&ring->published, memory_order_relaxed);
  const uint64_t read = atomic_load_explicit(&ring->consumed, memory_order_acquire);
  const uint64_t released = atomic_load_explicit(&ring->releasedFrames, memory_order_acquire);
  if (write - read >= VCPacketCapacity ||
      ring->writtenFrames - released + count > VCInputFrameCapacity) {
    return VCOverflow;
  }

  if (!(time->mFlags & kAudioTimeStampHostTimeValid) || !time->mHostTime) {
    return VCInvalid;
  }

  uint64_t channels = 0;
  for (uint32_t i = 0; i < input->mNumberBuffers; ++i) {
    const AudioBuffer *buffer = &input->mBuffers[i];
    if (!buffer->mData || !buffer->mNumberChannels ||
        count > buffer->mDataByteSize / sizeof(float) / buffer->mNumberChannels) {
      return VCInvalid;
    }
    channels += buffer->mNumberChannels;
  }
  if (channels != ring->channels || channels == 0) {
    return VCInvalid;
  }

  for (uint32_t frame = 0; frame < count; ++frame) {
    float sum = 0;
    for (uint32_t i = 0; i < input->mNumberBuffers; ++i) {
      const AudioBuffer *buffer = &input->mBuffers[i];
      const float *samples = buffer->mData;
      const uint32_t stride = buffer->mNumberChannels;
      for (uint32_t channel = 0; channel < stride; ++channel) {
        sum += samples[frame * stride + channel];
      }
    }

    ring->samples[(ring->writtenFrames + frame) % VCInputFrameCapacity] =
        sum / (float)ring->channels;
  }

  VCInputPacket *packet = &ring->packets[write % VCPacketCapacity];
  packet->status = VCInputStatusSamples;
  packet->hostTime = time->mHostTime;
  packet->frames = count;
  packet->hasSampleTime = (time->mFlags & kAudioTimeStampSampleTimeValid) != 0;
  packet->sampleTime = packet->hasSampleTime ? time->mSampleTime : 0;

  ring->writtenFrames += count;
  atomic_store_explicit(&ring->published, write + 1, memory_order_release);
  return 0;
}

static OSStatus receive(VCStorage *ring, const AudioTimeStamp *time, uint32_t count,
                        const AudioBufferList *input) CA_REALTIME_API {
  // Claim an open producer slot atomically with respect to close(). Late callbacks
  // must not turn a finished stream back into a waiting stream, even transiently.
  uint32_t idle = 0;
  if (count == 0 ||
      !atomic_compare_exchange_strong_explicit(&ring->flags, &idle, VCWriting, memory_order_acq_rel,
                                               memory_order_relaxed)) {
    return noErr;
  }

  const uint32_t failure = writePacket(ring, time, count, input);
  if (failure) {
    atomic_fetch_or_explicit(&ring->flags, VCClosed | failure, memory_order_release);
  }

  atomic_fetch_and_explicit(&ring->flags, ~VCWriting, memory_order_release);
  return noErr;
}

@implementation VCInputRing {
  VCStorage _ring;
}

- (instancetype)initWithChannelCount:(uint32_t)channels {
  self = [super init];
  if (self) {
    // Touch the backing pages before the audio thread can see them.
    volatile unsigned char *bytes = (volatile unsigned char *)&_ring;
    for (size_t i = 0; i < sizeof(_ring); i += 4096) {
      bytes[i] = 0;
    }
    atomic_init(&_ring.flags, 0);
    atomic_init(&_ring.published, 0);
    atomic_init(&_ring.consumed, 0);
    atomic_init(&_ring.releasedFrames, 0);
    _ring.channels = channels;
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
  const uint32_t flags = atomic_load_explicit(&_ring.flags, memory_order_acquire);
  const uint64_t available = atomic_load_explicit(&_ring.published, memory_order_acquire);
  const uint64_t read = atomic_load_explicit(&_ring.consumed, memory_order_relaxed);
  if (read == available) {
    if ((flags & (VCClosed | VCWriting)) != VCClosed) {
      return (VCInputPacket){.status = VCInputStatusWaiting};
    }
    if (flags & VCOverflow) {
      return (VCInputPacket){.status = VCInputStatusOverflow};
    }
    if (flags & VCInvalid) {
      return (VCInputPacket){.status = VCInputStatusInvalid};
    }
    return (VCInputPacket){.status = VCInputStatusFinished};
  }

  const VCInputPacket packet = _ring.packets[read % VCPacketCapacity];
  if (packet.frames > capacity) {
    return (VCInputPacket){.status = VCInputStatusInvalid};
  }

  const uint64_t released = atomic_load_explicit(&_ring.releasedFrames, memory_order_relaxed);
  const uint32_t start = released % VCInputFrameCapacity;
  const uint32_t first = MIN(VCInputFrameCapacity - start, packet.frames);
  memcpy(output, _ring.samples + start, first * sizeof(float));
  if (first < packet.frames) {
    memcpy(output + first, _ring.samples, (packet.frames - first) * sizeof(float));
  }

  atomic_store_explicit(&_ring.releasedFrames, released + packet.frames, memory_order_release);
  atomic_store_explicit(&_ring.consumed, read + 1, memory_order_release);
  return packet;
}

@end
