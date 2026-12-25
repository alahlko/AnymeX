import 'package:anymex/database/isar_models/chapter.dart';
import 'package:anymex/database/isar_models/episode.dart';
import 'package:anymex/models/Media/media.dart';
import 'package:get/get.dart';

enum DiscordKeys { token, profile }

/// Shared account profile model retained for settings and profile widgets.
class DiscordProfile {
  final String id;
  final String username;
  final String discriminator;
  final String? avatar;
  final String? banner;
  final String? email;
  final bool verified;
  final int? premiumType;

  DiscordProfile({
    required this.id,
    required this.username,
    required this.discriminator,
    this.avatar,
    this.banner,
    this.email,
    this.verified = false,
    this.premiumType,
  });

  String get displayName =>
      discriminator == '0' ? username : '$username#$discriminator';

  String get avatarUrl {
    if (avatar != null) {
      return 'https://cdn.discordapp.com/avatars/$id/$avatar.png?size=256';
    }
    final defaultAvatarNum = discriminator == '0'
        ? (BigInt.parse(id) >> 22).toInt() % 6
        : int.parse(discriminator) % 5;
    return 'https://cdn.discordapp.com/embed/avatars/$defaultAvatarNum.png';
  }

  String? get bannerUrl => banner == null
      ? null
      : 'https://cdn.discordapp.com/banners/$id/$banner.png?size=600';

  String get premiumTypeName => switch (premiumType) {
        1 => 'Nitro Classic',
        2 => 'Nitro',
        3 => 'Nitro Basic',
        _ => 'None',
      };

  factory DiscordProfile.fromJson(Map<String, dynamic> json) => DiscordProfile(
        id: json['id'],
        username: json['username'],
        discriminator: json['discriminator'] ?? '0',
        avatar: json['avatar'],
        banner: json['banner'],
        email: json['email'],
        verified: json['verified'] ?? false,
        premiumType: json['premium_type'],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'discriminator': discriminator,
        'avatar': avatar,
        'banner': banner,
        'email': email,
        'verified': verified,
        'premium_type': premiumType,
      };
}

/// Browser facade for the native desktop/mobile Discord presence integration.
/// Browser presence requires a separate authorized web integration.
class DiscordRPCController extends GetxController {
  static DiscordRPCController get instance => Get.find<DiscordRPCController>();

  final Rx<DiscordProfile?> profile = Rx<DiscordProfile?>(null);
  bool get isConnected => false;
  bool get isMobile => false;
  bool get isLoggedIn => false;
  bool get isLoading => false;
  bool get isEnabled => false;
  DiscordProfile? get userProfile => profile.value;

  Future<void> fetchUserProfile() async {}
  Future<void> onLoginSuccess(String token) async {}
  Future<void> connect() async {}
  Future<String> formatPresenceStringAsync(
    String template,
    Map<String, String> variables,
  ) async => template;

  Future<void> updateAnimePresence({
    required Media anime,
    required Episode episode,
    required String totalEpisodes,
  }) async {}

  Future<void> updateAnimePresencePaused({
    required Media anime,
    required Episode episode,
    required String totalEpisodes,
  }) async {}

  Future<void> updateMangaPresence({
    required Media manga,
    required Chapter chapter,
    required String totalChapters,
    int currentPage = 1,
    int? totalPages,
  }) async {}

  Future<void> updateMediaPresence({required Media media}) async {}

  Future<void> updateBrowsingPresence({
    String? activity,
    String? details,
  }) async {}

  Future<void> clearPresence() async {}
  Future<void> setEnabled(bool value) async {}
  Future<void> logout() async {}
}
