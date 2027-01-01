part of 'transport.dart';

/// Require both GM36 replies and both corresponding output handoffs on the
/// current wired route. Only the session initiates reads. An unsolicited
/// configuration or a universal identity reply alone never grants access.
final class _WiredCheck {
  _WiredCheck(this.route) {
    _restartDeadline();
  }

  final MidiTransport route;
  Timer? _timer;
  int? _address;
  bool _panelRequested = false;
  bool _panelSent = false;
  bool _settingsRequested = false;
  bool _settingsSent = false;
  bool _settingsReceived = false;

  bool get _current => identical(route._check, this);

  void cancel() => _timer?.cancel();

  void _restartDeadline() {
    cancel();
    _timer = Timer(const Duration(seconds: 8), () {
      if (_current) route.forgetPanel();
    });
  }

  // An unsolicited panel during the optional identity handoff cannot
  // satisfy the read that has yet to leave the driver.
  void beginPanel() {
    _panelRequested = true;
  }

  void panel(int address) {
    if (!_panelRequested || _address != null) {
      route.forgetPanel('Extra panel reply');
      return;
    }
    _address = address;
    route._outputCheckNeeded = false;
  }

  void delivered() {
    _panelSent = true;
    _advance();
  }

  void beginSettings() {
    if (_address == null || _settingsRequested) {
      route.forgetPanel('Settings requested out of order');
      throw StateError('Read the GM36 panel before verifying settings.');
    }
    _settingsRequested = true;
    _restartDeadline();
  }

  void settings(bool solicited) {
    if (!solicited || !_settingsRequested || _settingsReceived) {
      route.forgetPanel('Unexpected settings reply');
      return;
    }
    _settingsReceived = true;
    _advance();
  }

  void deliveredSettings() {
    _settingsSent = true;
    _advance();
  }

  void _advance() {
    if (!_current || !_panelSent || !_settingsReceived || !_settingsSent) {
      return;
    }
    if (!route.canCheckIdentity || route.storeArmed) {
      route.forgetPanel('GM36 check interrupted');
      return;
    }
    cancel();
    route._check = null;
    route._firstPanel = false;
    route._panelAddress = _address;
    route._verified = true;
    route._retry.reset();
    route._notify();
  }
}
