import 'package:flutter/material.dart';
import 'package:yuanying/modules/live/models/live_connection_status.dart';

class LiveConnectionOverlay extends StatelessWidget {
  final LiveConnectionPhase phase;
  final String channelName;
  final int lineIndex;
  final int lineCount;

  const LiveConnectionOverlay({
    super.key,
    required this.phase,
    required this.channelName,
    required this.lineIndex,
    required this.lineCount,
  });

  @override
  Widget build(BuildContext context) {
    if (phase == LiveConnectionPhase.idle ||
        phase == LiveConnectionPhase.playing) {
      return const SizedBox.shrink();
    }
    final failed = phase == LiveConnectionPhase.failed;
    final line = lineIndex + 1;
    final text = failed
        ? '${channelName.isEmpty ? '该频道' : channelName} · 所有线路均不可用'
        : phase == LiveConnectionPhase.switchingLine
        ? '$channelName · 正在尝试线路 $line/$lineCount'
        : '正在连接${channelName.isEmpty ? '频道' : ' $channelName'}…';
    return IgnorePointer(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.52),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (failed)
                const Icon(
                  Icons.error_outline_rounded,
                  color: Colors.white70,
                  size: 28,
                )
              else
                const SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.5,
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
