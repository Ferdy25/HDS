import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' as rendering;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'active_workspace_identity.dart';

/// Const-compatible replacement for the existing Home greeting Text.
/// All existing Text styling is forwarded unchanged.
class HdsIdentityGreeting extends ConsumerWidget {
  const HdsIdentityGreeting(
    this.fallback, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
  });

  final String fallback;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final TextWidthBasis? textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final identity = ref.watch(activeWorkspaceIdentityProvider);
    final name = identity?.displayName?.trim();
    final greeting = name == null || name.isEmpty ? fallback : 'Hello, $name!';
    return Text(
      greeting,
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
    );
  }
}

// Replace only the original name placeholder. Other spans, styles, suffixes,
// recognizers and WidgetSpans remain intact. Rebuild from the original tree
// on each identity change so the previous account name cannot become a fallback.
final _homeNamePlaceholder = RegExp(r'^User\b', caseSensitive: false);

InlineSpan _resolveHomeName(InlineSpan span, String? name) {
  if (name == null || name.isEmpty || span is! TextSpan) {
    return span;
  }
  final originalText = span.text;
  final text = originalText?.replaceFirst(_homeNamePlaceholder, name);
  final children = span.children;
  final next = children?.map((child) => _resolveHomeName(child, name)).toList();
  var changed = text != originalText;
  if (children != null && next != null) {
    for (var i = 0; i < children.length; i++) {
      if (!identical(children[i], next[i])) {
        changed = true;
        break;
      }
    }
  }
  if (!changed) {
    return span;
  }
  return TextSpan(
    text: text,
    children: next,
    style: span.style,
    recognizer: span.recognizer,
    mouseCursor: span.mouseCursor,
    onEnter: span.onEnter,
    onExit: span.onExit,
    semanticsLabel: span.semanticsLabel?.replaceFirst(
      _homeNamePlaceholder,
      name,
    ),
    locale: span.locale,
    spellOut: span.spellOut,
  );
}

class HdsIdentityRichGreeting extends ConsumerWidget {
  const HdsIdentityRichGreeting(
    this.textSpan, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  });
  final InlineSpan textSpan;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final TextWidthBasis? textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final Color? selectionColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref
        .watch(activeWorkspaceIdentityProvider)
        ?.displayName
        ?.trim();
    return Text.rich(
      _resolveHomeName(textSpan, name),
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}

class HdsIdentityRichText extends ConsumerWidget {
  const HdsIdentityRichText({
    super.key,
    required this.text,
    this.textAlign = TextAlign.start,
    this.textDirection,
    this.softWrap = true,
    this.overflow = TextOverflow.clip,
    this.textScaler = TextScaler.noScaling,
    this.maxLines,
    this.locale,
    this.strutStyle,
    this.textWidthBasis = TextWidthBasis.parent,
    this.textHeightBehavior,
    this.selectionRegistrar,
    this.selectionColor,
  });
  final InlineSpan text;
  final TextAlign textAlign;
  final TextDirection? textDirection;
  final bool softWrap;
  final TextOverflow overflow;
  final TextScaler textScaler;
  final int? maxLines;
  final Locale? locale;
  final StrutStyle? strutStyle;
  final TextWidthBasis textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final rendering.SelectionRegistrar? selectionRegistrar;
  final Color? selectionColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref
        .watch(activeWorkspaceIdentityProvider)
        ?.displayName
        ?.trim();
    return RichText(
      text: _resolveHomeName(text, name),
      textAlign: textAlign,
      textDirection: textDirection,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      locale: locale,
      strutStyle: strutStyle,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionRegistrar: selectionRegistrar,
      selectionColor: selectionColor,
    );
  }
}
