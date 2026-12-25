/// Browser deployments receive links through normal HTTP routes.
void registerProtocolHandler(
  String scheme, {
  String? executable,
  List<String>? arguments,
}) {}

void unregisterProtocolHandler(String scheme) {}

void registerMediaFileAssociations({String? executable}) {}
