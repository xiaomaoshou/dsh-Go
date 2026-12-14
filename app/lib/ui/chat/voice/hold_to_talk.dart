// 按住输入框说话:整屏压暗,中间一个气泡实时显示转写、下面一行「松手 发送」,
// 底部一整块发送区,它上沿并排两颗「取消」「编辑」胶囊。手指往上滑离开输入条
// 之后,胶囊才可以被选;滑到左边松手是取消,滑到右边松手是编辑,留在中间松手
// 就是发送。
//
// 只画,不接手势:手指始终由输入条上那个长按识别器拿着,这里全程 IgnorePointer,
// 免得浮层自己抢走已经开始的这一次拖动。

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../theme/theme.dart';
import 'voice_controller.dart';
import 'voice_widgets.dart';

/// 松手时手指停在哪一边。
enum HoldChoice { none, cancel, edit }

/// 按住说话的浮层:压暗 + 气泡 + 「松手 发送」+ 发送区 + 发送区上沿的两颗胶囊。
class HoldToTalkLayer extends StatelessWidget {
  const HoldToTalkLayer({
    super.key,
    required this.voice,
    required this.input,
    required this.live,
    required this.choice,
  });

  final VoiceInputController voice;

  /// 转写落在草稿里([VoiceInputController] 直接写它),气泡照着读。
  final TextEditingController input;

  /// 手指还按着。松开后浮层再留一会儿,等这一轮转写落地。
  final ValueListenable<bool> live;

  /// 滑到了哪一边。
  final ValueListenable<HoldChoice> choice;

  /// 发送区在安全区之上占的高度。
  static const _sendArea = 120.0;

  /// 胶囊和发送区上沿之间的缝。
  static const _capsuleGap = 16.0;

  /// 胶囊的高度。
  static const capsuleHeight = 58.0;

  /// 两颗胶囊在屏幕上的那一条。手指抬到这一条里才算在选,判定和眼睛看到的
  /// 位置用同一份几何,不另外估一个位移阈值。
  static Rect capsuleBand(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final bottom = size.height - MediaQuery.paddingOf(context).bottom - _sendArea - _capsuleGap;
    return Rect.fromLTRB(0, bottom - capsuleHeight, size.width, bottom);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final surfaces = DshSurfaces.of(context);
    final insets = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final l10n = context.l10n;
    final panel = insets.bottom + _sendArea;

    return Stack(
      children: [
        // 压暗:气泡和胶囊之外的东西都退到后面去。
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(color: Colors.black.withValues(alpha: 0.66)),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: Padding(
              padding: EdgeInsets.fromLTRB(24, insets.top + 24, 24, panel + _capsuleGap),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: math.min(size.width * 0.76, 420),
                        maxHeight: size.height * 0.46,
                      ),
                      child: _Bubble(voice: voice, input: input, choice: choice),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ValueListenableBuilder<bool>(
                    valueListenable: live,
                    builder: (context, live, child) => AnimatedOpacity(
                      opacity: live ? 1 : 0,
                      duration: AppMotion.of(context, AppMotion.quick),
                      child: child,
                    ),
                    child: ValueListenableBuilder<HoldChoice>(
                      valueListenable: choice,
                      builder: (context, choice, _) => AnimatedSwitcher(
                        duration: AppMotion.of(context, AppMotion.quick),
                        child: Text(
                          switch (choice) {
                            HoldChoice.cancel => l10n.chatHoldReleaseToCancel,
                            HoldChoice.edit => l10n.chatHoldReleaseToEdit,
                            HoldChoice.none => l10n.chatHoldReleaseToSend,
                          },
                          key: ValueKey(choice),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.82),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // 发送区:手指就停在这块上,松手发送;它也是「取消」「编辑」的落点背景。
        // 不用玻璃:背后是一层压暗的黑色,模糊出来还是黑色,只有实色才立得住。
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(AppShape.xl)),
                border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6))),
              ),
              child: SizedBox(height: panel),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: panel + _capsuleGap,
          child: IgnorePointer(
            child: ValueListenableBuilder<bool>(
              valueListenable: live,
              builder: (context, live, child) => AnimatedSlide(
                offset: live ? Offset.zero : const Offset(0, 0.4),
                duration: AppMotion.of(context, AppMotion.standard),
                curve: AppMotion.enter,
                child: AnimatedOpacity(
                  opacity: live ? 1 : 0,
                  duration: AppMotion.of(context, AppMotion.quick),
                  child: child,
                ),
              ),
              child: ValueListenableBuilder<HoldChoice>(
                valueListenable: choice,
                builder: (context, choice, _) => Row(
                  children: [
                    Expanded(
                      child: _Capsule(
                        label: l10n.commonCancel,
                        armed: choice == HoldChoice.cancel,
                        tone: scheme.error,
                        onTone: scheme.onError,
                        fill: surfaces.pill,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _Capsule(
                        label: l10n.commonEdit,
                        armed: choice == HoldChoice.edit,
                        tone: scheme.primary,
                        onTone: scheme.onPrimary,
                        fill: surfaces.pill,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 中间那颗:有字就是字,没字就是「正在聆听…」加音量条。
class _Bubble extends StatelessWidget {
  const _Bubble({required this.voice, required this.input, required this.choice});

  final VoiceInputController voice;
  final TextEditingController input;
  final ValueListenable<HoldChoice> choice;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final surfaces = DshSurfaces.of(context);
    final style = AppType.chatBody(context, color: surfaces.onUserBubble);
    return ListenableBuilder(
      listenable: Listenable.merge([voice, input, choice]),
      builder: (context, _) {
        final text = input.text.trim();
        final waiting = voice.phase == VoicePhase.transcribing
            ? l10n.chatTranscribingEllipsis
            : l10n.chatListeningEllipsis;
        // 划到「取消」时气泡让一让,手指停在哪边一眼看得出。
        return AnimatedOpacity(
          opacity: choice.value == HoldChoice.cancel ? 0.45 : 1,
          duration: AppMotion.of(context, AppMotion.quick),
          child: DecoratedBox(
            decoration: ShapeDecoration(color: surfaces.userBubble, shape: AppShape.bubble),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: text.isEmpty
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        VoiceWaveform(level: voice.level, active: voice.phase == VoicePhase.listening),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            waiting,
                            style: style.copyWith(color: surfaces.onUserBubble.withValues(alpha: 0.7)),
                          ),
                        ),
                      ],
                    )
                  // 话多就往上长,长到框顶为止;再长就跟着最后一句走,
                  // 不截断——说的字得看得见。
                  : SingleChildScrollView(
                      reverse: true,
                      child: Text(text, style: style),
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// 底部那颗胶囊:滑到它上面就亮起来。
class _Capsule extends StatelessWidget {
  const _Capsule({
    required this.label,
    required this.armed,
    required this.tone,
    required this.onTone,
    required this.fill,
  });

  final String label;
  final bool armed;

  /// 滑到上面时的底色 / 字色。
  final Color tone;
  final Color onTone;

  /// 平时的玻璃。
  final GlassStyle fill;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).colorScheme.onSurface;
    return AnimatedScale(
      scale: armed ? 1.04 : 1,
      duration: AppMotion.of(context, AppMotion.quick),
      curve: AppMotion.enter,
      child: GlassSurface(
        tier: GlassTier.pill,
        stadium: true,
        style: armed ? fill.copyWith(fill: tone, fallbackFill: tone) : fill,
        child: SizedBox(
          height: HoldToTalkLayer.capsuleHeight,
          child: Center(
            child: AnimatedDefaultTextStyle(
              duration: AppMotion.of(context, AppMotion.quick),
              style:
                  Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: armed ? onTone : text,
                    fontWeight: FontWeight.w500,
                  ) ??
                  TextStyle(color: armed ? onTone : text),
              child: Text(label),
            ),
          ),
        ),
      ),
    );
  }
}
