class LocalProfile {
  LocalProfile({required String name, required String bio})
    : name = name.trim(),
      bio = bio.trim() {
    if (this.name.isEmpty || this.name.length > 60) {
      throw const FormatException('Name must contain 1–60 characters.');
    }
    if (this.bio.length > 160) {
      throw const FormatException('Bio must contain at most 160 characters.');
    }
  }

  factory LocalProfile.guest() => LocalProfile(name: 'Guest User', bio: '');

  factory LocalProfile.fromJson(Map<String, dynamic> json) =>
      LocalProfile(name: json['name'] as String, bio: json['bio'] as String);

  final String name;
  final String bio;

  Map<String, String> toJson() => {'name': name, 'bio': bio};
}

abstract interface class LocalProfileRepository {
  Future<LocalProfile> read();
  Future<void> write(LocalProfile profile);
}
