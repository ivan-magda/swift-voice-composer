#import <AVFAudio/AVFAudio.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

enum { VCInputFrameCapacity = 1 << 17 };

typedef NS_ENUM(uint32_t, VCInputStatus) {
  VCInputStatusWaiting,
  VCInputStatusSamples,
  VCInputStatusFinished,
  VCInputStatusOverflow,
  VCInputStatusInvalid
};

typedef struct {
  VCInputStatus status;
  uint64_t hostTime;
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

- (VCInputPacket)readInto:(float *)output
                 capacity:(uint32_t)capacity NS_SWIFT_NAME(read(into:capacity:));

/// Prevent new writes. A callback already in flight can finish publishing its packet.
- (void)close;

@end

NS_ASSUME_NONNULL_END
