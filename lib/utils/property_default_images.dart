class PropertyDefaultImages {
  static String getImage(String? propertyType) {
    switch (propertyType) {
      case "بيت":
        return "assets/images/defaults/house.png";

      case "شقة":
        return "assets/images/defaults/apartment.png";

      case "أرض":
        return "assets/images/defaults/land.png";

      case "محل":
        return "assets/images/defaults/shop.png";

      case "عمارة":
        return "assets/images/defaults/building.png";

      case "مزرعة":
        return "assets/images/defaults/farm.png";

      default:
        return "assets/images/defaults/house.png";
    }
  }

  /// إرجاع أول صورة متوفرة للعقار أو الصورة الافتراضية للعرض فقط عند خلو القائمة.
  static String resolveDisplayImage({
    List<dynamic>? images,
    String? imageUrl,
    String? propertyType,
  }) {
    if (images != null) {
      for (final item in images) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) return s;
      }
    }
    final direct = imageUrl?.trim() ?? '';
    if (direct.isNotEmpty) return direct;
    return getImage(propertyType);
  }
}
