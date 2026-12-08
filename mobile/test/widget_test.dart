import 'package:flutter_test/flutter_test.dart';
import 'package:tvremotelock_mobile/channel/channel_selector.dart';
import 'package:tvremotelock_mobile/main.dart';
import 'package:tvremotelock_mobile/models/tv_models.dart';

void main() {
  testWidgets('renders TV list shell', (tester) async {
    await tester.pumpWidget(const TvRemoteLockApp());
    expect(find.text('TvRemoteLock'), findsOneWidget);
  });

  test('ChannelSelector prefers LAN over remote', () {
    final selector = ChannelSelector();
    const device = TvDeviceEntry(
      deviceId: 'dev-1',
      deviceName: 'Living Room TV',
      hasLanToken: true,
      boundToAccount: true,
    );

    expect(
      selector.select(
        device: device,
        lanReachable: true,
        accountSignedIn: true,
      ),
      TvChannelKind.lan,
    );
    expect(
      selector.select(
        device: device,
        lanReachable: false,
        accountSignedIn: true,
      ),
      TvChannelKind.remote,
    );
    expect(
      selector.select(
        device: device,
        lanReachable: false,
        accountSignedIn: false,
      ),
      TvChannelKind.unreachable,
    );
  });
}
