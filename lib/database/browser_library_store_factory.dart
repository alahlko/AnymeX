import 'package:sembast/sembast.dart';

import 'browser_library_store_factory_stub.dart'
    if (dart.library.js_interop) 'browser_library_store_factory_web.dart'
    as platform;

DatabaseFactory browserLibraryDatabaseFactory() =>
    platform.browserLibraryDatabaseFactory();
