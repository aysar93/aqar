import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../bookings/booking_my_venues_screen.dart';
import '../../bookings/booking_reels_screen.dart';
import '../../bookings/booking_screen.dart';
import '../../office/join_office/join_office_screen.dart';
import '../../office/screens/office_profile_screen.dart';
import '../../office/screens/offices_screen.dart';
import '../../reels/screens/reels_screen.dart';
import '../../representatives/screens/representative_join_request_screen.dart';
import '../../screens/add_property/add_property_screen.dart';
import '../../screens/all_properties_screen.dart';
import '../../screens/favorites_screen.dart';
import '../../screens/property_request/property_request_screen.dart';
import '../../services/property_service.dart';
import '../../utils/property_navigator.dart';
import '../models/campaign_model.dart';
import 'campaign_service.dart';

/// Dispatches campaign CTA buttons strictly to real navigable screens & verified links.
class CampaignActionRouter {
  CampaignActionRouter._();

  static Future<void> handleAction(
    BuildContext context,
    CampaignModel campaign, {
    bool isPreview = false,
  }) async {
    if (!isPreview) {
      unawaited(CampaignService().recordClick(campaign.id));
    }
    if (!context.mounted) return;

    final target = campaign.actionTarget.trim();

    switch (campaign.actionType) {
      case CampaignActionType.joinRepresentative:
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => RepresentativeJoinRequestScreen(
              sourceCampaignId: isPreview ? null : campaign.id,
            ),
          ),
        );
        return;

      case CampaignActionType.joinOffice:
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const JoinOfficeScreen()),
        );
        return;

      case CampaignActionType.addProperty:
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const AddPropertyScreen()),
        );
        return;

      case CampaignActionType.propertyRequest:
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const PropertyRequestScreen()),
        );
        return;

      case CampaignActionType.bookings:
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const BookingScreen()),
        );
        return;

      case CampaignActionType.addVenue:
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const BookingVenueEditor(ownerMode: true),
          ),
        );
        return;

      case CampaignActionType.myVenues:
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const BookingMyVenuesScreen()),
        );
        return;

      case CampaignActionType.propertyReels:
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ReelsScreen()),
        );
        return;

      case CampaignActionType.bookingReels:
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const BookingReelsScreen()),
        );
        return;

      case CampaignActionType.officesDirectory:
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const OfficesScreen()),
        );
        return;

      case CampaignActionType.favorites:
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const FavoritesScreen()),
        );
        return;

      case CampaignActionType.allProperties:
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const AllPropertiesScreen(mode: 'all'),
          ),
        );
        return;

      case CampaignActionType.propertyDetails:
        if (target.isEmpty) {
          _showNotice(context, 'لم يتم تحديد معرّف العقار لهذه الحملة.');
          return;
        }
        try {
          final prop = await PropertyService.getPropertyById(target);
          if (!context.mounted) return;
          if (prop == null) {
            _showNotice(context, 'العقار غير متوفر حالياً.');
            return;
          }
          PropertyNavigator.open(context, prop);
        } catch (_) {
          if (context.mounted) {
            _showNotice(context, 'تعذر تحميل بيانات العقار حالياً. تحقق من الاتصال.');
          }
        }
        return;

      case CampaignActionType.officeProfile:
        if (target.isEmpty) {
          _showNotice(context, 'لم يتم تحديد معرّف المكتب لهذه الحملة.');
          return;
        }
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => OfficeProfileScreen(officeId: target),
          ),
        );
        return;

      case CampaignActionType.venueDetails:
        if (target.isEmpty) {
          _showNotice(context, 'لم يتم تحديد معرّف المكان لهذه الحملة.');
          return;
        }
        try {
          final snap = await FirebaseFirestore.instance
              .collection('booking_venues')
              .doc(target)
              .get();
          if (!context.mounted) return;
          final venue = snap.data();
          if (venue == null) {
            _showNotice(context, 'المكان غير متوفر حالياً.');
            return;
          }
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => BookingRequestScreen(
                venueId: target,
                venue: venue,
              ),
            ),
          );
        } catch (_) {
          if (context.mounted) {
            _showNotice(context, 'تعذر تحميل بيانات المكان حالياً. تحقق من الاتصال.');
          }
        }
        return;

      case CampaignActionType.externalUrl:
        final uri = Uri.tryParse(target);
        if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
          _showNotice(context, 'الرابط الخارجي غير صالح؛ يجب أن يبدأ بـ https://');
          return;
        }
        try {
          final launched =
              await launchUrl(uri, mode: LaunchMode.externalApplication);
          if (!launched && context.mounted) {
            _showNotice(context, 'تعذر فتح الرابط الخارجي على هذا الجهاز.');
          }
        } catch (_) {
          if (context.mounted) {
            _showNotice(context, 'تعذر فتح الرابط الخارجي حالياً.');
          }
        }
        return;

      case CampaignActionType.whatsapp:
        var digits = target.replaceAll(RegExp(r'[^0-9]'), '');
        if (digits.startsWith('00')) {
          digits = digits.substring(2);
        } else if (digits.startsWith('07') && digits.length == 11) {
          digits = '964${digits.substring(1)}';
        }
        if (digits.length < 8) {
          _showNotice(context, 'رقم واتساب غير صالح.');
          return;
        }
        try {
          final waUri = Uri.parse('https://wa.me/$digits');
          final launched =
              await launchUrl(waUri, mode: LaunchMode.externalApplication);
          if (!launched && context.mounted) {
            _showNotice(context, 'تعذر فتح تطبيق واتساب على هذا الجهاز.');
          }
        } catch (_) {
          if (context.mounted) {
            _showNotice(context, 'تعذر فتح واتساب حالياً.');
          }
        }
        return;

      case CampaignActionType.futureComingSoon:
        await showDialog<void>(
          context: context,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: const Text(
                'قريباً في عقارات الانبار',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: Text(
                campaign.description.trim().isNotEmpty
                    ? campaign.description.trim()
                    : 'هذه الخدمة قيد التجهيز وسيتم إطلاقها قريباً ضمن منصة عقارات الانبار.',
                style: const TextStyle(fontFamily: 'Cairo', height: 1.6),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    'حسناً',
                    style: TextStyle(fontFamily: 'Cairo'),
                  ),
                ),
              ],
            ),
          ),
        );
        return;
    }
  }

  static void _showNotice(BuildContext context, String msg) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontFamily: 'Cairo')),
      ),
    );
  }
}
