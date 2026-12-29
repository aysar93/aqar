import '../bookings/booking_screen.dart' show bookingCall;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'banner_model.dart';

enum BannerPlacement { home, bookings }

class BannerService {
  static String collectionName(BannerPlacement placement) =>
      placement == BannerPlacement.bookings ? "booking_banners" : "banners";
  static CollectionReference<Map<String, dynamic>> _collection(
          BannerPlacement placement) =>
      FirebaseFirestore.instance.collection(collectionName(placement));

  /// جميع البنرات مرتبة حسب الترتيب
  static Stream<List<BannerModel>> banners(
      {BannerPlacement placement = BannerPlacement.home}) {
    return _collection(placement).orderBy("order").snapshots().map(
          (snapshot) => snapshot.docs
              .map((doc) => BannerModel.fromFirestore(doc))
              .toList(),
        );
  }

  /// البنرات المفعلة فقط
  static Stream<List<BannerModel>> activeBanners(
      {BannerPlacement placement = BannerPlacement.home}) {
    return _collection(placement)
        .where("isActive", isEqualTo: true)
        .orderBy("order")
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => BannerModel.fromFirestore(doc))
              .toList(),
        );
  }

  /// إضافة بنر
  static Future<void> add(BannerModel banner,
      {BannerPlacement placement = BannerPlacement.home}) {
    if (placement == BannerPlacement.bookings) throw StateError('استخدم مسار حفظ بنرات الحجوزات الآمن');
    return _collection(placement).add(banner.toMap());
  }

  /// تعديل بنر
  static Future<void> update(
    String id,
    Map<String, dynamic> data, {
    BannerPlacement placement = BannerPlacement.home,
  }) {
    if (placement == BannerPlacement.bookings) {
      return _collection(placement).doc(id).get().then((snapshot) async {
        final merged = <String, dynamic>{...?snapshot.data(), ...data};
        await bookingCall('saveBookingBanner', {
          'bannerId': id,
          'banner': {
            'title': (merged['title'] ?? '').toString(),
            'subtitle': (merged['subtitle'] ?? '').toString(),
            if (merged['ctaText'] is String &&
                (merged['ctaText'] as String).trim().isNotEmpty)
              'ctaText': (merged['ctaText'] as String).trim(),
            'type': (merged['type'] ?? 'external').toString(),
            'targetId': (merged['targetId'] ?? '').toString(),
            'isActive': merged['isActive'] == true,
            'order': merged['order'] is num ? (merged['order'] as num).toInt() : 1,
          },
        });
      });
    }
    return _collection(placement).doc(id).update(data);
  }

  /// حذف بنر
  static Future<void> delete(String id,
      {BannerPlacement placement = BannerPlacement.home}) {
    if (placement == BannerPlacement.bookings) return bookingCall('deleteBookingBanner', {'bannerId': id}).then((_) {});
    return _collection(placement).doc(id).delete();
  }
}
