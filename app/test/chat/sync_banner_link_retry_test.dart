// The sync banner ("重新同步") used to only call ChatController.resync(), which
// reopens the follow on the client the mux still holds. A link that gave up
// never revives that client, so the tap changed nothing and the only way back
// was the remote-host page's "重新连接". These cases pin the banner to the link.

import 'package:dsh_app/remote/relay/relay_backend.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../plugins/support/fake_plugin_host.dart' show FakeMuxLink;
import '../remote/support/fake_relay.dart';
import 'support/composer_fakes.dart';
import 'support/harness.dart';

const _host = HostRef.relay('mac');

class _SelectedHost extends ActiveHostController {
  @override
  HostRef build() => _host;
}

class _Wire extends FakeRpcCarrier {
  _Wire() : super({'speech/catalog': (_) => readySpeechCatalog()});

  @override
  Future<DshMuxLink> openLink(MuxOptions options) async => FakeMuxLink();
}

class _Relay extends FakeRelayBackend {
  _Relay() : super(user: sampleRelayUser);
  late RelayStateCallback stateChanged;
  final wires = <DshClient, _Wire>{};

  @override
  Future<DshClient> connectHost(RelayHost host, {RelayStateCallback? onState}) async {
    stateChanged = onState!;
    onState(RelayConnectionState.connecting, null);
    onState(RelayConnectionState.handshaking, null);
    connected.add(host.id);
    final wire = _Wire();
    final client = DshClient.withCarrier(wire);
    wires[client] = wire;
    await client.mux.start();
    return client;
  }
}

class _Chat extends FakeChatController {
  _Chat(super.sessionId, super.initial);

  var resyncs = 0;

  @override
  Future<bool> resync() async {
    resyncs++;
    return false;
  }
}

class _Scene {
  _Scene(this.backend, this.link, this.chat, this.container);

  final _Relay backend;
  final RelayHostLink link;
  final _Chat chat;
  final ProviderContainer container;

  DshClient get client => container.read(activeConnectionProvider).requireValue!.client;

  static Future<_Scene> mount(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    usePhoneView(tester);
    mockClipboard(tester);
    final backend = _Relay();
    final link = RelayHostLink(backend: backend, hostId: _host.id, resolveHost: () async => sampleRelayHosts.first);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));
      await link.close();
    });
    final chat = _Chat('first-chat', const ChatState(loading: false, syncing: true));
    final harness = ChatHarness(session: 'first-chat');
    await tester.pumpWidget(
      testApp(
        const ChatScreen(),
        overrides: [
          for (final override in harness.overrides)
            if (override.origin != activeConnectionProvider && override.origin != chatProvider) override,
          activeHostProvider.overrideWith(_SelectedHost.new),
          hostLinkProvider.overrideWith((ref, host) => link),
          hostNameProvider.overrideWith((ref, host) => 'Workstation'),
          chatProvider.overrideWith2((id) => chat),
        ],
      ),
    );
    final container = ProviderScope.containerOf(tester.element(find.byType(ChatScreen)));
    await container.read(remoteConnectionProvider(_host).future);
    await pumpFrames(tester);
    return _Scene(backend, link, chat, container);
  }

  Future<void> until(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 100 && !ready(); i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(ready(), isTrue, reason: 'condition did not settle');
  }
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('the sync banner restarts a link that gave up', (tester) async {
    final scene = await _Scene.mount(tester);
    final before = scene.client;
    expect(find.text('重新同步'), findsOneWidget);
    scene.backend.stateChanged(RelayConnectionState.failed, const HostLinkError(HostLinkErrorKind.other, 'closed'));
    await tester.pump();
    await tester.pump();
    expect(find.text('重新同步'), findsOneWidget);
    await tester.tap(find.text('重新同步'));
    await scene.until(tester, () => scene.backend.connected.length == 2);
    await pumpFrames(tester);
    expect(scene.client, isNot(same(before)));
    expect(scene.chat.resyncs, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a healthy link leaves the banner to the follow alone', (tester) async {
    final scene = await _Scene.mount(tester);
    final before = scene.client;
    await tester.tap(find.text('重新同步'));
    await pumpFrames(tester);
    expect(scene.backend.connected, hasLength(1));
    expect(scene.client, same(before));
    expect(scene.chat.resyncs, 1);
    expect(tester.takeException(), isNull);
  });
}
