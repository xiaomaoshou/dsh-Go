// 按住输入框说话: an empty draft held down starts dictation behind a dimmed
// layer (the bubble mirrors the transcript), releasing sends it, sliding up
// and left cancels, sliding up and right keeps the words in the draft.

import 'package:dsh_app/ui/chat/composer.dart';
import 'package:dsh_app/ui/chat/mention/mention_text_controller.dart';
import 'package:dsh_app/ui/chat/voice/hold_to_talk.dart';
import 'package:dsh_app/ui/chat/voice/voice_bridge.dart';
import 'package:dsh_app/ui/chat/voice/voice_controller.dart';
import 'package:dsh_app/ui/chat/widgets/attachments.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/composer_fakes.dart';
import 'support/harness.dart';

class _Rig {
  _Rig({FakeVoiceBridge? bridge}) : bridge = bridge ?? FakeVoiceBridge();

  final FakeVoiceBridge bridge;
  final input = MentionTextController();
  final focus = FocusNode();
  late final voice = VoiceInputController(
    input: input,
    bridge: bridge,
    client: () => null,
    observeLifecycle: false,
  );
  var sent = 0;

  Future<void> pump(WidgetTester tester) async {
    usePhoneView(tester);
    addTearDown(voice.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Composer(
                  controller: input,
                  connected: true,
                  running: false,
                  onSend: () => sent++,
                  onStop: () {},
                  leading: AttachButton(onPressed: () {}),
                  focusNode: focus,
                  voice: voice,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }
}

Finder get _field => find.byType(TextField);

/// The composer's own hint reads 「正在聆听…」 too while dictating.
Finder _inLayer(Finder matching) => find.descendant(of: find.byType(HoldToTalkLayer), matching: matching);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Presses the field and holds past the long-press deadline.
Future<TestGesture> _hold(WidgetTester tester) async {
  final gesture = await tester.startGesture(tester.getCenter(_field));
  await tester.pump(const Duration(milliseconds: 420));
  await _settle(tester);
  return gesture;
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('holding an empty draft listens, releasing sends', (tester) async {
    final rig = _Rig();
    await rig.pump(tester);

    final gesture = await _hold(tester);
    expect(rig.bridge.calls, ['permission', 'recognizer']);
    expect(rig.voice.phase, VoicePhase.listening);
    expect(find.text('松手 发送'), findsOneWidget);
    expect(_inLayer(find.text('正在聆听…')), findsOneWidget);
    expect(_inLayer(find.text('取消')), findsOneWidget);
    expect(_inLayer(find.text('编辑')), findsOneWidget);

    rig.bridge.emit(const VoicePartial('明天下午三点'));
    await tester.pump();
    expect(find.text('明天下午三点'), findsWidgets);

    await gesture.up();
    await tester.pump();
    expect(rig.bridge.calls.last, 'stop');
    expect(rig.voice.phase, VoicePhase.transcribing);

    rig.bridge.emit(const VoiceFinal('明天下午三点'));
    rig.bridge.emit(const VoiceEnd());
    await _settle(tester);
    expect(rig.sent, 1);
    expect(rig.input.text, '明天下午三点');
    expect(find.text('松手 发送'), findsNothing);
  });

  testWidgets('nothing heard: nothing is sent', (tester) async {
    final rig = _Rig();
    await rig.pump(tester);
    final gesture = await _hold(tester);
    await gesture.up();
    await tester.pump();
    rig.bridge.emit(const VoiceError(7));
    await _settle(tester);
    expect(rig.sent, 0);
    expect(rig.input.text, '');
    expect(find.text('没有听清，再说一次'), findsOneWidget);
    expect(find.text('松手 发送'), findsNothing);
  });

  testWidgets('sliding onto the cancel capsule cancels, sideways alone does not', (tester) async {
    final rig = _Rig();
    await rig.pump(tester);
    final gesture = await _hold(tester);
    rig.bridge.emit(const VoicePartial('算了'));
    await tester.pump();

    // 还停在输入条那一行,只往左挪:手指没到胶囊上,就不该选中。
    await gesture.moveBy(const Offset(-120, 0));
    await tester.pump();
    expect(find.text('松手 发送'), findsOneWidget);

    await gesture.moveTo(tester.getCenter(_inLayer(find.text('取消'))));
    await tester.pump();
    expect(find.text('松手 取消'), findsOneWidget);

    await gesture.up();
    await _settle(tester);
    expect(rig.bridge.calls.last, 'cancel');
    expect(rig.sent, 0);
    expect(rig.input.text, '');
    expect(rig.voice.phase, VoicePhase.idle);
    expect(find.text('松手 取消'), findsNothing);
  });

  testWidgets('sliding onto the edit capsule keeps the words in the draft, unsent', (tester) async {
    final rig = _Rig();
    await rig.pump(tester);
    final gesture = await _hold(tester);
    rig.bridge.emit(const VoicePartial('明天下午三点'));
    await tester.pump();

    await gesture.moveTo(tester.getCenter(_inLayer(find.text('编辑'))));
    await tester.pump();
    expect(find.text('松手 编辑'), findsOneWidget);

    await gesture.up();
    await tester.pump();
    expect(rig.bridge.calls.last, 'stop');
    rig.bridge.emit(const VoiceFinal('明天下午三点'));
    rig.bridge.emit(const VoiceEnd());
    await _settle(tester);
    expect(rig.sent, 0);
    expect(rig.input.text, '明天下午三点');
    expect(rig.voice.phase, VoicePhase.idle);
  });

  testWidgets('a long transcript grows the bubble instead of cutting it off', (tester) async {
    final rig = _Rig();
    await rig.pump(tester);
    final gesture = await _hold(tester);

    final long = '这是一段很长很长的口述内容用来把气泡撑高' * 12;
    rig.bridge.emit(VoicePartial(long));
    await _settle(tester);

    final shown = tester.widget<Text>(_inLayer(find.text(long)));
    expect(shown.maxLines, isNull);
    expect(shown.overflow, isNull);
    expect(_inLayer(find.byType(SingleChildScrollView)), findsOneWidget);

    await gesture.up();
    rig.bridge.emit(VoiceFinal(long));
    rig.bridge.emit(const VoiceEnd());
    await _settle(tester);
  });

  testWidgets('when the final wording differs, the bubble shows it for a beat before sending', (tester) async {
    final rig = _Rig();
    await rig.pump(tester);
    final gesture = await _hold(tester);
    rig.bridge.emit(const VoicePartial('明天下午三点'));
    await _settle(tester);

    await gesture.up();
    await tester.pump();
    rig.bridge.emit(const VoiceFinal('明天下午三点。'));
    rig.bridge.emit(const VoiceEnd());
    await tester.pump();

    // 最终结果换了说法:气泡先停在最终结果上,还没发出去。
    expect(rig.sent, 0);
    expect(find.byType(HoldToTalkLayer), findsOneWidget);
    expect(_inLayer(find.text('明天下午三点。')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 500));
    await _settle(tester);
    expect(rig.sent, 1);
    expect(find.byType(HoldToTalkLayer), findsNothing);
  });

  testWidgets('a cursor already in the field keeps its own long press', (tester) async {
    final rig = _Rig();
    await rig.pump(tester);
    rig.focus.requestFocus();
    await tester.pump();

    final gesture = await _hold(tester);
    expect(find.byType(HoldToTalkLayer), findsNothing);
    expect(rig.voice.phase, VoicePhase.idle);
    expect(rig.bridge.calls, isEmpty);

    await gesture.up();
    await _settle(tester);
    expect(rig.sent, 0);
  });

  testWidgets('a short press types instead of listening', (tester) async {
    final rig = _Rig();
    await rig.pump(tester);
    final gesture = await tester.startGesture(tester.getCenter(_field));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await _settle(tester);
    expect(rig.bridge.calls, isEmpty);
    expect(find.text('松手 发送'), findsNothing);
  });

  testWidgets('a draft with words keeps its own long press', (tester) async {
    final rig = _Rig();
    await rig.pump(tester);
    rig.input.text = '你好';
    await _settle(tester);
    final gesture = await tester.startGesture(tester.getCenter(_field));
    await tester.pump(const Duration(milliseconds: 420));
    await _settle(tester);
    expect(rig.bridge.calls, isEmpty);
    expect(find.text('松手 发送'), findsNothing);
    await gesture.up();
    await _settle(tester);
    expect(rig.sent, 0);
  });
}
