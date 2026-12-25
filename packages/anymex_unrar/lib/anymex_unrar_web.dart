/// Browser implementation of the native UnRAR API surface.
///
/// Browsers cannot open arbitrary local archive paths. A browser archive
/// reader must use browser file handles and a web-compatible decoder.
class AnymeXUnrar {
  static bool extractCover(String archivePath, String targetCoverPath) =>
      false;

  static int extractImages(String archivePath, String destDir) =>
      throw UnsupportedError('RAR archives are not supported in a browser.');
}
