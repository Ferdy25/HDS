import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../home/presentation/widgets/hds_dark_theme.dart';
import '../../journal/presentation/journal_import.dart' show prepareImage;
import '../data/profile_appearance.dart';
import '../domain/local_profile.dart';

typedef ProfileDraft = ({LocalProfile profile, ProfileAppearance look});

class ProfileBanner extends StatelessWidget {
  const ProfileBanner({
    super.key,
    required this.look,
    required this.name,
    this.onAvatar,
    this.onBanner,
    this.badge,
  });
  final ProfileAppearance look;
  final String name;
  final VoidCallback? onAvatar, onBanner;
  final Widget? badge;
  @override
  Widget build(BuildContext context) {
    final tint = Color(look.color);
    final placeholder = Center(
      child: Text(
        name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
        style: const TextStyle(
          color: hdsInk,
          fontWeight: FontWeight.w700,
          fontSize: 29,
        ),
      ),
    );
    final cover = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(tint, Colors.white, .12)!,
            tint,
            Color.lerp(tint, homeBackground, .52)!,
          ],
          stops: const [0, .48, 1],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final height = (box.maxWidth * .32).clamp(96.0, 170.0);
        return SizedBox(
          height: height + 42,
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: height,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(22),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      cover,
                      if (look.banner != null)
                        Image.memory(
                          look.banner!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => cover,
                        ),
                      if (onBanner != null)
                        Positioned(
                          top: 10,
                          right: 10,
                          child: IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: homeBackground,
                              foregroundColor: hdsInk,
                              minimumSize: const Size.square(48),
                            ),
                            onPressed: onBanner,
                            tooltip: 'Change banner photo',
                            icon: const Icon(
                              Icons.add_photo_alternate_outlined,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 16,
                bottom: 0,
                child: Material(
                  color: homeGlass,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onAvatar,
                    child: Semantics(
                      button: onAvatar != null,
                      label: 'Profile photo',
                      child: SizedBox.square(
                        dimension: 88,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(4),
                              child: ClipOval(
                                child: ColoredBox(
                                  color: tint,
                                  child: look.avatar == null
                                      ? placeholder
                                      : Image.memory(
                                          look.avatar!,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              placeholder,
                                        ),
                                ),
                              ),
                            ),
                            if (onAvatar != null)
                              const Positioned(
                                right: 0,
                                bottom: 0,
                                child: CircleAvatar(
                                  radius: 15,
                                  backgroundColor: homeOrange,
                                  foregroundColor: homeBackground,
                                  child: Icon(
                                    Icons.photo_camera_outlined,
                                    size: 17,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (badge != null)
                Positioned(
                  right: 12,
                  bottom: 0,
                  left: 112,
                  child: Align(alignment: Alignment.centerRight, child: badge!),
                ),
            ],
          ),
        );
      },
    );
  }
}

class ProfileEditor extends StatefulWidget {
  const ProfileEditor({
    super.key,
    required this.profile,
    required this.look,
    this.canEditText = true,
  });
  final LocalProfile profile;
  final ProfileAppearance look;
  final bool canEditText;
  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  late final _name = TextEditingController(text: widget.profile.name);
  late final _bio = TextEditingController(text: widget.profile.bio);
  late Uint8List? avatar = widget.look.avatar, banner = widget.look.banner;
  late int color = widget.look.color;
  final form = GlobalKey<FormState>();
  bool picking = false;
  String? error;
  ProfileAppearance get look =>
      ProfileAppearance(color: color, avatar: avatar, banner: banner);
  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> choose(bool cover) async {
    if (picking) return;
    FocusScope.of(context).unfocus();
    setState(() {
      picking = true;
      error = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: cover ? 1440 : 512,
        maxHeight: cover ? 900 : 512,
        imageQuality: 82,
        requestFullMetadata: false,
      );
      if (file == null || !mounted) return;
      final bytes = await prepareImage(await file.readAsBytes());
      if (bytes.isEmpty || bytes.length > 4 * 1024 * 1024) {
        throw const FormatException();
      }
      if (!mounted) return;
      Object? failure;
      await precacheImage(
        MemoryImage(bytes),
        context,
        onError: (e, _) => failure = e,
      );
      if (failure != null) throw const FormatException();
      if (!mounted) return;
      setState(() {
        if (cover) {
          banner = bytes;
        } else {
          avatar = bytes;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not open this photo. Try a smaller JPEG or PNG.',
        );
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  void save() {
    if (!form.currentState!.validate()) return;
    Navigator.pop<ProfileDraft>(context, (
      profile: LocalProfile(name: _name.text, bio: _bio.text),
      look: look,
    ));
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: hdsDarkTheme(context),
    child: Material(
      color: homeGlass,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Cancel',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                    const Expanded(
                      child: Text(
                        'Edit profile',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: hdsInk,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: picking ? null : save,
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                  child: Form(
                    key: form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 10),
                        ProfileBanner(
                          look: look,
                          name: _name.text,
                          onAvatar: () => choose(false),
                          onBanner: () => choose(true),
                        ),
                        if (picking) const LinearProgressIndicator(),
                        if (error != null)
                          Text(
                            error!,
                            style: const TextStyle(color: Color(0xffffb4ab)),
                          ),
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: () => choose(false),
                              child: const Text('Profile photo'),
                            ),
                            TextButton(
                              onPressed: () => choose(true),
                              child: const Text('Banner photo'),
                            ),
                            if (avatar != null)
                              TextButton(
                                onPressed: () => setState(() => avatar = null),
                                child: const Text('Remove photo'),
                              ),
                            if (banner != null)
                              TextButton(
                                onPressed: () => setState(() => banner = null),
                                child: const Text('Remove banner'),
                              ),
                          ],
                        ),
                        const Text(
                          'Banner color',
                          style: TextStyle(
                            color: hdsInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Wrap(
                          children: [
                            for (final entry in profileColors.entries)
                              Semantics(
                                selected:
                                    banner == null && color == entry.value,
                                child: IconButton(
                                  tooltip: entry.key,
                                  onPressed: () => setState(() {
                                    color = entry.value;
                                    banner = null;
                                  }),
                                  icon: CircleAvatar(
                                    radius: 16,
                                    backgroundColor: Color(entry.value),
                                    child:
                                        banner == null && color == entry.value
                                        ? const Icon(
                                            Icons.check,
                                            color: Colors.white,
                                            size: 20,
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _name,
                          enabled: widget.canEditText,
                          maxLength: 60,
                          style: const TextStyle(color: hdsInk),
                          decoration: const InputDecoration(
                            labelText: 'Display name',
                          ),
                          onChanged: (_) => setState(() {}),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Enter a name'
                              : v.trim().length > 60
                              ? 'Use up to 60 characters'
                              : null,
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _bio,
                          enabled: widget.canEditText,
                          maxLength: 160,
                          minLines: 2,
                          maxLines: 4,
                          style: const TextStyle(color: hdsInk),
                          validator: (v) => (v ?? '').trim().length > 160
                              ? 'Use up to 160 characters'
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Bio (optional)',
                          ),
                        ),
                        if (!widget.canEditText)
                          const Text(
                            'Sign in again to change your name or bio.',
                            style: TextStyle(color: homeHighlight),
                          ),
                        const Text(
                          'Photos and banner color stay on this device.',
                          style: TextStyle(color: hdsMuted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
