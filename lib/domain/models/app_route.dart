/// All top-level routes in NoCapSender.
enum AppPage {
  home('NoCapSender'),
  send('Send files'),
  receive('Receive files'),
  text('Send & type text'),
  settings('Settings'),
  history('Transfer history'),
  about('About NoCapSender'),
  privacy('Privacy & Security');

  const AppPage(this.title);

  /// Page title rendered in the AdaptiveAppShell top navigation bar.
  final String title;
}
