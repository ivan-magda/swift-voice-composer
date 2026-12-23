#import <AVFAudio/AVFAudio.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// How many mono frames the ring can hold, and so the most that one packet can contain.
enum { VCInputFrameCapacity = 1 << 17 };

typedef NS_ENUM(uint32_t, VCInputStatus) {
  /// Nothing to read yet. The ring is open, or a last packet is still being written.
  VCInputStatusWaiting,

  /// A packet was read, and its samples were copied to the output buffer.
  VCInputStatusSamples,

  /// The ring is closed and every packet has been read.
  VCInputStatusFinished,

  /// Intake stopped because the reader fell too far behind.
  VCInputStatusOverflow,

  /// Intake stopped at input without a host time or with an unexpected layout.
  /// Also returned when the reader's buffer is too small for the next packet.
  VCInputStatusInvalid
};

/// The result of one read. The fields after `status` describe one audio callback and are set only
/// for `VCInputStatusSamples`.
typedef struct {
  VCInputStatus status;
  uint64_t hostTime;

  /// Meaningful only when `hasSampleTime` is true.
  double sampleTime;

  uint32_t frames;
  bool hasSampleTime;
} VCInputPacket;

/// One audio I/O producer, one polling consumer. Closing is safe from a third thread.
NS_SWIFT_SENDABLE
@interface VCInputRing : NSObject

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithChannelCount:(uint32_t)channelCount NS_DESIGNATED_INITIALIZER;

- (AVAudioSinkNode *)makeSinkNode;

/// The same receiver used on systems before version 27.
@property(nonatomic, readonly) AVAudioSinkNodeReceiverBlock receiver;

/// Copies the mono samples of the oldest unread packet to `output`, which has room for `capacity`
/// frames.
- (VCInputPacket)readInto:(float *)output
                 capacity:(uint32_t)capacity NS_SWIFT_NAME(read(into:capacity:));

/// Prevent new writes. A callback already in flight can finish publishing its packet.
- (void)close;

@end

NS_ASSUME_NONNULL_END
