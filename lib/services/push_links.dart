/// Whether a service worker with this [scope] belongs to the page with the address [base]. In a shared browser
/// every person has a page, and with it a worker, below the same server.
bool isOwnScope(String scope, String base) => scope == Uri.parse(base).resolve('./').toString();

/// The page asked for with `?open=` in [url], and the address without it.
({String page, String rest})? openIn(Uri url) {
  final page = url.queryParameters['open']?.trim() ?? '';
  if (page.isEmpty) return null;
  final others = {...url.queryParametersAll}..remove('open');
  final path = '${url.origin}${url.path}';
  final query = others.isEmpty ? '' : '?${Uri(queryParameters: others).query}';
  return (page: page, rest: '$path$query${url.hasFragment ? '#${url.fragment}' : ''}');
}
