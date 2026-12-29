/// The Worker selection is shared by the public and records clients.
final workerApiOrigin =
    parseWorkerApiOrigin(const String.fromEnvironment('GG_API_ORIGIN'));

bool isLoopbackApiHost(String host) =>
    const {'localhost', '127.0.0.1', '::1'}.contains(host);

String parseWorkerApiOrigin(String value, {String setting = 'GG_API_ORIGIN'}) {
  if (value.isEmpty) return '';
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !RegExp(r'^https?://[^/?#@\\\s]+/?$', caseSensitive: false)
          .hasMatch(value) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      (uri.scheme != 'https' &&
          !(uri.scheme == 'http' && isLoopbackApiHost(uri.host)))) {
    throw ArgumentError(
        '$setting must be an HTTPS origin or loopback HTTP origin.');
  }
  return uri.origin;
}
