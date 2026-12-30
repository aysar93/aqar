import 'package:aqar/moderation/user_blocks.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:smooth_page_indicator/smooth_page_indicator.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'property_request_home_card.dart';
import '../../../screens/property_requests/all_property_requests_screen.dart';
import '../../../screens/property_requests/property_request_details_screen.dart';

/// Deduplicates, sorts newest-first (with deterministic ID tie-breaker), and
/// slices property requests for safe incremental pagination without dropping
/// newly approved requests when >20 exist.
({List<T> items, bool hasMore}) paginatePropertyRequests<T>({
  required List<T> allItems,
  required String Function(T item) idOf,
  required DateTime? Function(T item) createdAtOf,
  required int limit,
}) {
  final seen = <String>{};
  final unique = <T>[];
  for (final item in allItems) {
    if (seen.add(idOf(item))) {
      unique.add(item);
    }
  }
  unique.sort((a, b) {
    final aTime = createdAtOf(a);
    final bTime = createdAtOf(b);
    if (aTime == null && bTime == null) {
      return idOf(b).compareTo(idOf(a));
    }
    if (aTime == null) return 1;
    if (bTime == null) return -1;
    final cmp = bTime.compareTo(aTime);
    return cmp != 0 ? cmp : idOf(b).compareTo(idOf(a));
  });
  final effectiveLimit = limit < 1 ? 1 : limit;
  final hasMore = unique.length > effectiveLimit;
  final items = hasMore ? unique.sublist(0, effectiveLimit) : unique;
  return (items: items, hasMore: hasMore);
}

class PropertyRequestsSection extends StatefulWidget {
  const PropertyRequestsSection({super.key});

  @override
  State<PropertyRequestsSection> createState() =>
      _PropertyRequestsSectionState();
}

class _PropertyRequestsSectionState extends State<PropertyRequestsSection> {
  static const Color _gold = Color(0xffC5A16B);

  late PageController _pageController;
  bool _controllerInitialized = false;
  double _lastWidth = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final width = MediaQuery.sizeOf(context).width;
    if (_controllerInitialized && (width - _lastWidth).abs() < 2) return;
    _lastWidth = width;

    final viewportFraction = width < 360
        ? 0.85
        : width < 600
            ? 0.65
            : width < 900
                ? 0.48
                : 0.34;

    final initialPage = _controllerInitialized && _pageController.hasClients
        ? (_pageController.page?.round() ?? _currentPage)
        : _currentPage;

    if (_controllerInitialized) {
      final old = _pageController;
      _pageController = PageController(
        viewportFraction: viewportFraction,
        initialPage: initialPage,
        keepPage: false,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    } else {
      _pageController = PageController(
        viewportFraction: viewportFraction,
        initialPage: initialPage,
        keepPage: false,
      );
      _controllerInitialized = true;
    }
  }

  static const int _pageSize = 20;
  int _currentPage = 0;
  int _visibleLimit = _pageSize;
  bool _loadingMore = false;
  bool _isAdmin = false;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _requestsStream;

  @override
  void initState() {
    super.initState();
    _requestsStream = FirebaseFirestore.instance
        .collection('property_requests')
        .where('status', isEqualTo: 'approved')
        .safeSnapshots();
    _checkAdmin();
  }

  void _loadMoreRequests(int totalCount) {
    if (_loadingMore || _visibleLimit >= totalCount) return;
    setState(() {
      _loadingMore = true;
      _visibleLimit = (_visibleLimit + _pageSize).clamp(_pageSize, totalCount);
      _loadingMore = false;
    });
  }

  Future<void> _checkAdmin() async {
    try {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        if (mounted) {
          setState(() {
            _isAdmin = false;
          });
        }
        return;
      }

      final document = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      if (!mounted) return;

      setState(() {
        _isAdmin = document.data()?['isAdmin'] == true;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isAdmin = false;
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: _requestsStream,
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();

        if (snapshot.hasError) {
          debugPrint(
            "PropertyRequestsSection ERROR: "
            "${snapshot.error}",
          );

          return const SizedBox.shrink();
        }

        final rawRequests = snapshot.data?.docs.toList() ?? [];
        final page = paginatePropertyRequests<QueryDocumentSnapshot>(
          allItems: rawRequests,
          idOf: (d) => d.id,
          createdAtOf: (d) {
            final data = d.data() as Map<String, dynamic>;
            final ts = data['createdAt'];
            return ts is Timestamp ? ts.toDate() : null;
          },
          limit: _visibleLimit,
        );
        final requests = page.items;
        final hasMore = page.hasMore;

        if (requests.isEmpty) {
          return const SizedBox.shrink();
        }

        return Container(
          margin: const EdgeInsets.only(
            bottom: 20,
          ),
          padding: const EdgeInsets.only(
            top: 6,
            bottom: 4,
          ),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF0F172A)
                : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xffC5A16B).withValues(alpha: 0.10)
                  : const Color(0xFFE2E8F0),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.black26
                    : Colors.black.withValues(alpha: .04),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionHeader(context),
                const SizedBox(height: 12),
                ClipRect(
                  child: SizedBox(
                    height: 250,
                    child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: PageView.builder(
                        controller: _pageController,
                        reverse: false,
                        padEnds: false,
                      physics: const BouncingScrollPhysics(),
                      itemCount: requests.length + (hasMore ? 1 : 0),
                      findChildIndexCallback: (key) {
                        if (key is! ValueKey<String>) return null;
                        final index =
                            requests.indexWhere((item) => item.id == key.value);
                        return index < 0 ? null : index;
                      },
                      onPageChanged: (index) {
                        if (!mounted) return;

                        setState(() {
                          _currentPage = index;
                        });
                        if (hasMore && index >= requests.length - 3) {
                          _loadMoreRequests(rawRequests.length);
                        }
                      },
                      itemBuilder: (context, index) {
                        if (index >= requests.length) {
                          return Center(
                            child: _loadingMore
                                ? const CircularProgressIndicator(
                                    color: _gold,
                                    strokeWidth: 2,
                                  )
                                : TextButton.icon(
                                    onPressed: () =>
                                        _loadMoreRequests(rawRequests.length),
                                    icon: const Icon(Icons.expand_more_rounded,
                                        color: _gold),
                                    label: const Text(
                                      'عرض المزيد من الطلبات',
                                      style: TextStyle(
                                        color: _gold,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                          );
                        }
                        final doc = requests[index];

                        final data = doc.data() as Map<String, dynamic>;

                        return AnimatedBuilder(
                          key: ValueKey(doc.id),
                          animation: _pageController,
                          builder: (context, child) {
                            double scale = 1.0;

                            if (_pageController.hasClients &&
                                _pageController.position.haveDimensions) {
                              final page = _pageController.page ??
                                  _currentPage.toDouble();

                              scale = (1 - ((page - index).abs() * 0.08)).clamp(
                                0.90,
                                1.0,
                              );
                            }

                            return Transform.scale(
                              scale: scale,
                              child: child,
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                            ),
                            child: PropertyRequestHomeCard(
                              requestId: doc.id,
                              data: data,
                              isAdmin: _isAdmin,
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        PropertyRequestDetailsScreen(
                                      requestId: doc.id,
                                      data: data,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        );
                      },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: AnimatedSmoothIndicator(
                    textDirection: TextDirection.rtl,
                    activeIndex: _safeCurrentPage(
                      requests.length,
                    ),
                    count: requests.length,
                    effect: ExpandingDotsEffect(
                      dotHeight: 8,
                      dotWidth: 8,
                      expansionFactor: 3,
                      spacing: 6,
                      dotColor: Theme.of(context).brightness == Brightness.dark
                          ? Colors.white.withValues(alpha: 0.18)
                          : const Color(0xFFCBD5E1),
                      activeDotColor: _gold,
                    ),
                    onDotClicked: (index) {
                      _pageController.animateToPage(
                        index,
                        duration: const Duration(
                          milliseconds: 350,
                        ),
                        curve: Curves.easeOut,
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sectionHeader(
    BuildContext context,
  ) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 4,
                height: 27,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xffD8BD95),
                      Color(0xffC5A16B),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      "طلبات العقارات",
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : const Color(0xFF0F172A),
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        letterSpacing: .3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      "العقارات التي يبحث عنها المستخدمون",
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white54
                            : const Color(0xFF64748B),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Transform.translate(
                offset: const Offset(12, 8),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AllPropertyRequestsScreen(),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _gold.withValues(alpha: 0.35),
                          width: 1,
                        ),
                      ),
                      child: const Text(
                        "عرض الكل",
                        style: TextStyle(
                          color: _gold,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          )),
    );
  }

  int _safeCurrentPage(int count) {
    if (count <= 0) {
      return 0;
    }

    if (_currentPage >= count) {
      _currentPage = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageController.hasClients) {
          _pageController.jumpToPage(0);
        }
      });
      return 0;
    }

    return _currentPage;
  }
}
