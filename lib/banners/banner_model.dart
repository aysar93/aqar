import 'package:cloud_firestore/cloud_firestore.dart';

class BannerModel {
  final String id;
  final String title;
  final String subtitle;
  final String? ctaText;
  final String imageUrl;
  final String? mediaId;
  final String type;
  final String targetId;
  final bool isActive;
  final int order;
  final Timestamp? createdAt;

  BannerModel({
    required this.id,
    required this.title,
    required this.subtitle,
    this.ctaText,
    required this.imageUrl,
    this.mediaId,
    required this.type,
    required this.targetId,
    required this.isActive,
    required this.order,
    this.createdAt,
  });

  /// Returns the trimmed CTA button label, or `null` when empty/blank.
  /// Never falls back to a default hardcoded label.
  String? get effectiveCtaText {
    final trimmed = ctaText?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  factory BannerModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    final rawCta = data['ctaText']?.toString().trim();

    return BannerModel(
      id: doc.id,
      title: data['title']?.toString() ?? '',
      subtitle: data['subtitle']?.toString() ?? '',
      ctaText: (rawCta == null || rawCta.isEmpty) ? null : rawCta,
      imageUrl: data['imageUrl']?.toString() ?? '',
      mediaId: data['mediaId'] as String?,
      type: data['type']?.toString() ?? 'property',
      targetId: data['targetId']?.toString() ?? '',
      isActive: data['isActive'] as bool? ?? true,
      order: data['order'] is num ? (data['order'] as num).toInt() : 0,
      createdAt: data['createdAt'] is Timestamp
          ? data['createdAt'] as Timestamp
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    final normalizedCta = effectiveCtaText;
    return {
      'title': title,
      'subtitle': subtitle,
      'ctaText': normalizedCta,
      'imageUrl': imageUrl,
      'type': type,
      'targetId': targetId,
      'isActive': isActive,
      'order': order,
      'createdAt': createdAt ?? FieldValue.serverTimestamp(),
    };
  }
}
