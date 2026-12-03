import 'package:flutter/material.dart';

/// Circle avatar for a review row (owner-approved S2 design): the reviewer's
/// real profile photo when they have one, the letter fallback when they do
/// not. [photoUrl] is the server-written `reviews.reviewer_avatar_url`; it is
/// never client-supplied, and it may be null for older rows.
class ReviewerAvatar extends StatelessWidget {
  const ReviewerAvatar({
    super.key,
    required this.name,
    this.photoUrl,
    this.radius = 16,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String? name;
  final String? photoUrl;
  final double radius;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final letter = (name?.trim().isNotEmpty ?? false)
        ? name!.trim().characters.first.toUpperCase()
        : 'U';
    final url = photoUrl?.trim() ?? '';

    return CircleAvatar(
      radius: radius,
      backgroundColor:
          backgroundColor ?? scheme.primary.withValues(alpha: 0.15),
      // A broken or unreachable URL falls back to the letter underneath.
      foregroundImage: url.isEmpty ? null : NetworkImage(url),
      onForegroundImageError: url.isEmpty ? null : (_, __) {},
      child: Text(
        letter,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: foregroundColor ?? scheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
