import 'package:http/http.dart' as http;

http.Client createBrowserHttpClient() =>
    throw UnsupportedError('A browser HTTP client is only available on Web.');
