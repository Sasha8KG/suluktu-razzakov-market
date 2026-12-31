import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/formatters/kyrgyz_phone_formatter.dart';
import 'core/validation/profile_completion_utils.dart';
import 'core/config/app_localizations.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/listing_photo_utils.dart';
import 'core/utils/listing_search_utils.dart';
import 'core/utils/vip_receipt_utils.dart';
import 'core/utils/chat_message_utils.dart';
import 'widgets/listing_shimmer.dart';
import 'widgets/market_splash_screen.dart';

class SuluktuMarketApp extends StatefulWidget {
  const SuluktuMarketApp({super.key});

  @override
  State<SuluktuMarketApp> createState() => _SuluktuMarketAppState();
}

class _SuluktuMarketAppState extends State<SuluktuMarketApp> {
  Locale _locale = const Locale('ky');

  @override
  void initState() {
    super.initState();
    _restoreLocale();
  }

  Future<void> _restoreLocale() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString('market_language');
    if (!mounted || saved == null ||
        !const ['ky', 'ru', 'uz', 'tg'].contains(saved)) {
      return;
    }
    setState(() => _locale = Locale(saved));
  }

  void _setLocale(String languageCode) {
    if (!const ['ky', 'ru', 'uz', 'tg'].contains(languageCode)) return;
    setState(() => _locale = Locale(languageCode));
    SharedPreferences.getInstance().then(
      (preferences) => preferences.setString('market_language', languageCode),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Сүлүктү Раззаков МАРКЕТ KG',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      // Framework controls use English; marketplace text uses the selected language.
      locale: const Locale('en'),
      supportedLocales: const [Locale('en')],
      home: MarketSplashScreen(
        child: MarketHomePage(
          locale: _locale,
          onLocaleChanged: _setLocale,
        ),
      ),
    );
  }
}

class _MarketListing {
  const _MarketListing({
    required this.id,
    required this.title,
    required this.price,
    required this.description,
    required this.category,
    this.currency = 'KGS',
    this.photoUrls = const [],
    this.sellerPhone = '',
    this.sellerId,
    this.createdAt,
  });

  final String id;
  final String title;
  final String price;
  final String description;
  final String category;
  final String currency;
  final List<String> photoUrls;
  final String sellerPhone;
  final String? sellerId;
  final DateTime? createdAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'price': price,
        'description': description,
        'category': category,
        'currency': currency,
        'photo_urls': photoUrls,
        'seller_phone': sellerPhone,
        'user_id': sellerId,
        'created_at': createdAt?.toUtc().toIso8601String(),
      };

  factory _MarketListing.fromJson(Map<String, dynamic> json) {
    final title = json['title'] as String;
    final price = json['price'].toString();
    final category = json['category'] as String;
    return _MarketListing(
      id: json['id'] as String? ?? '${title}_${price}_$category',
      title: title,
      price: price,
      description: json['description'] as String? ?? '',
      category: category,
      currency: json['currency'] as String? ?? 'KGS',
      photoUrls: (json['photo_urls'] as List<dynamic>? ?? const []).map((item) => item.toString()).toList(),
      sellerPhone: json['seller_phone'] as String? ?? '',
      sellerId: json['user_id'] as String?,
      createdAt: json['created_at'] == null ? null : DateTime.tryParse(json['created_at'].toString()),
    );
  }
}

class MarketHomePage extends StatefulWidget {
  const MarketHomePage({
    required this.locale,
    required this.onLocaleChanged,
    super.key,
  });

  final Locale locale;
  final ValueChanged<String> onLocaleChanged;

  @override
  State<MarketHomePage> createState() => _MarketHomePageState();
}

class _MarketHomePageState extends State<MarketHomePage> with WidgetsBindingObserver {
  String get _accountKey => _supabaseClient?.auth.currentUser?.id ?? 'guest';

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _featuredScrollController = ScrollController();
  Timer? _featuredAutoScrollTimer;
  bool _categoriesExpanded = false;
  String _listingSortMode = 'newest';
  bool _isAppActive = true;
  bool _isFeaturedUserScrolling = false;
  final List<_MarketListing> _listings = [];
  final Set<String> _favoriteIds = {};
  bool _isLoading = true;
  bool _favoritesOnly = false;
  String? _lastCloudSaveError;
  StreamSubscription<AuthState>? _authSubscription;
  String _activeAccountKey = 'guest';
  bool _isVipActive = false;
  final Set<String> _vipSellerIds = <String>{};
  bool _isMarketplaceAdmin = false;
  bool _isAccountBlocked = false;
  String _accountRestrictionReason = '';
  String _mbankPhone = '';
  String _paymentQrUrl = '';
  num _vipPrice = 1000;
  DateTime? _vipUntil;

  SupabaseClient? get _supabaseClient {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeAccountKey = _accountKey;
    final client = _supabaseClient;
    if (client != null) {
      _authSubscription = client.auth.onAuthStateChange.listen((state) {
        final nextAccountKey = state.session?.user.id ?? 'guest';
        if (nextAccountKey != _activeAccountKey) {
          unawaited(_handleAccountChanged(nextAccountKey));
        }
      });
    }
    _loadListings();
    unawaited(_refreshAccountAccess());
    unawaited(_restoreHomePreferences(accountKey: _activeAccountKey));
    _refreshVipStatus();
    _refreshPaymentAndAdminState();
    _featuredAutoScrollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || !_isAppActive || _isFeaturedUserScrolling ||
          MediaQuery.maybeOf(context)?.disableAnimations == true ||
          !_featuredScrollController.hasClients) return;
      final position = _featuredScrollController.position;
      if (position.maxScrollExtent <= 0) {
        if (position.pixels != 0) _featuredScrollController.jumpTo(0);
        return;
      }
      if (position.pixels > position.maxScrollExtent) {
        _featuredScrollController.jumpTo(position.maxScrollExtent);
        return;
      }
      final next = position.pixels + 220;
      if (next >= position.maxScrollExtent) {
        _featuredScrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeInOut,
        );
      } else {
        _featuredScrollController.animateTo(next, duration: const Duration(milliseconds: 900), curve: Curves.easeInOut);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _showFirstLoginLanguageGuide());
  }

  Future<void> _handleAccountChanged(String accountKey) async {
    if (!mounted || accountKey == _activeAccountKey) return;
    _activeAccountKey = accountKey;
    setState(() {
      _isLoading = true;
      _categoriesExpanded = false;
      _listingSortMode = 'newest';
      _listings.clear();
      _favoriteIds.clear();
      _favoritesOnly = false;
      _selectedCategory = null;
      _searchQuery = '';
      _searchController.clear();
      _isVipActive = false;
      _vipSellerIds.clear();
      _isMarketplaceAdmin = false;
      _mbankPhone = '';
      _paymentQrUrl = '';
      _vipPrice = 1000;
      _vipUntil = null;
    });
    await _refreshAccountAccess();
    if (_isAccountBlocked) return;
    await _loadListings(accountKey: accountKey);
    await _restoreHomePreferences(accountKey: accountKey);
    await _refreshVipStatus();
    await _refreshPaymentAndAdminState();
  }

  Future<void> _restoreHomePreferences({String? accountKey}) async {
    final targetAccountKey = accountKey ?? _accountKey;
    try {
      final preferences = await SharedPreferences.getInstance();
      final savedSort = preferences.getString('market_home_sort_v1_$targetAccountKey');
      final savedExpanded = preferences.getBool('market_categories_expanded_v1_$targetAccountKey');
      if (!mounted || _activeAccountKey != targetAccountKey) return;
      setState(() {
        _listingSortMode = const ['newest', 'priceLow', 'priceHigh'].contains(savedSort)
            ? savedSort!
            : 'newest';
        _categoriesExpanded = savedExpanded ?? false;
      });
    } catch (_) {
      // Preferences are optional; keep the safe compact/newest defaults.
    }
  }

  Future<void> _persistHomePreferences({String? accountKey}) async {
    final targetAccountKey = accountKey ?? _accountKey;
    final sortMode = _listingSortMode;
    final categoriesExpanded = _categoriesExpanded;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString('market_home_sort_v1_$targetAccountKey', sortMode);
      await preferences.setBool(
        'market_categories_expanded_v1_$targetAccountKey',
        categoriesExpanded,
      );
    } catch (_) {
      // A preference write must never block marketplace browsing.
    }
  }

  Future<void> _refreshVipStatus() async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      if (mounted) {
        setState(() {
          _isVipActive = false;
          _vipUntil = null;
        });
      }
      return;
    }
    try {
      final profile = await client
          .from('profiles')
          .select('is_vip,vip_until')
          .eq('user_id', user.id)
          .maybeSingle();
      final untilValue = profile?['vip_until'];
      final until = untilValue is String ? DateTime.tryParse(untilValue) : null;
      final active = profile?['is_vip'] == true &&
          (until == null || until.isAfter(DateTime.now().toUtc()));
      if (!mounted || _accountKey != user.id) return;
      setState(() {
        _isVipActive = active;
        _vipUntil = until;
      });
    } catch (_) {
      if (!mounted || _accountKey != user.id) return;
      setState(() {
        _isVipActive = false;
        _vipUntil = null;
      });
    }
  }

  Future<void> _refreshVipSellerIds() async {
    final client = _supabaseClient;
    final sellerIds = _listings
        .map((listing) => listing.sellerId)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (client == null || sellerIds.isEmpty) {
      if (mounted && _vipSellerIds.isNotEmpty) {
        setState(_vipSellerIds.clear);
      }
      return;
    }
    try {
      final rows = await client.rpc(
        'get_public_vip_seller_ids',
        params: {'p_seller_ids': sellerIds},
      ) as List;
      final activeIds = rows.map((row) {
        if (row is Map) return row['seller_id'].toString();
        return row.toString();
      }).where((id) => id.isNotEmpty).toSet();
      if (!mounted) return;
      setState(() {
        _vipSellerIds
          ..clear()
          ..addAll(activeIds);
      });
    } catch (_) {
      // VIP badges are optional presentation; never block listing browsing.
    }
  }

  bool _isVipSeller(_MarketListing listing) =>
      listing.sellerId != null && _vipSellerIds.contains(listing.sellerId);

  Widget _vipBadge(String localizationKey) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3CD),
        border: Border.all(color: const Color(0xFFD6A32A)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.workspace_premium, size: 13, color: Color(0xFF9A6800)),
          const SizedBox(width: 3),
          Text(
            _formText(localizationKey),
            style: const TextStyle(
              color: Color(0xFF805500),
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showFirstLoginLanguageGuide() async {
    final user = _supabaseClient?.auth.currentUser;
    if (user == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    final key = 'market_language_guide_seen_${user.id}';
    if (prefs.getBool(key) == true || !mounted) return;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'Language selection',
      transitionDuration: const Duration(milliseconds: 450),
      pageBuilder: (dialogContext, animation, secondaryAnimation) => AlertDialog(
        title: Text(_guideText('title')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_guideText('body')),
          const SizedBox(height: 16),
          for (final item in const [
            ('ky', '🇰🇬 Кыргызча'), ('ru', '🇷🇺 Русский'),
            ('uz', '🇺🇿 O‘zbekcha'), ('tg', '🇹🇯 Тоҷикӣ'),
          ])
            ListTile(title: Text(item.$2), trailing: widget.locale.languageCode == item.$1 ? const Icon(Icons.check_circle) : null,
              onTap: () async {
                widget.onLocaleChanged(item.$1);
                await prefs.setBool(key, true);
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              }),
        ]),
      ),
      transitionBuilder: (context, animation, secondaryAnimation, child) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack), child: child),
      ),
    );
  }

  String _guideText(String part) {
    const words = {
      'ky': {'title': 'Тилди тандаңыз', 'body': 'Колдонмону кайсы тилде колдонгуңуз келет? Каалаган убакта өзгөртө аласыз.', 'emptyCabinet': 'Сиз азырынча жарыя берген жоксуз.'},
      'ru': {'title': 'Выберите язык', 'body': 'На каком языке вам удобно пользоваться приложением? Позже язык можно изменить.', 'emptyCabinet': 'Вы ещё не публиковали объявления.'},
      'uz': {'title': 'Tilni tanlang', 'body': 'Ilovadan qaysi tilda foydalanmoqchisiz? Tilni keyin ham o‘zgartirishingiz mumkin.', 'emptyCabinet': 'Siz hali e’lon joylashtirmagansiz.'},
      'tg': {'title': 'Забонро интихоб кунед', 'body': 'Барномаро бо кадом забон истифода бурдан мехоҳед? Баъдтар низ метавонед онро иваз кунед.', 'emptyCabinet': 'Шумо ҳоло эълон нашр накардаед.'},
    };
    return words[widget.locale.languageCode]![part]!;
  }


  Future<void> _refreshAccountAccess() async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      if (mounted) setState(() {
        _isAccountBlocked = false;
        _accountRestrictionReason = '';
      });
      return;
    }
    try {
      final raw = await client.rpc('get_marketplace_account_status');
      final status = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (!mounted || _accountKey != user.id) return;
      setState(() {
        _isAccountBlocked = status['is_blocked'] == true;
        _accountRestrictionReason = status['reason']?.toString() ?? '';
      });
    } catch (_) {
      // Keep access if the optional restriction migration is not installed yet.
    }
  }

  Future<void> _refreshPaymentAndAdminState() async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      if (mounted) {
        setState(() {
          _isMarketplaceAdmin = false;
          _mbankPhone = '';
          _paymentQrUrl = '';
        });
      }
      return;
    }
    try {
      final rawSettings = await client.rpc('get_vip_payment_settings');
      final settings = rawSettings is Map
          ? Map<String, dynamic>.from(rawSettings)
          : <String, dynamic>{};
      final isAdmin = await client.rpc('admin_is_marketplace_admin');
      if (!mounted || _accountKey != user.id) return;
      setState(() {
        _mbankPhone = settings['mbank_phone']?.toString() ?? '';
        _paymentQrUrl = settings['qr_image_url']?.toString() ?? '';
        _vipPrice = (settings['vip_price'] as num?) ?? 1000;
        _isMarketplaceAdmin = isAdmin == true;
      });
    } catch (_) {
      // Payment settings are optional until the corresponding SQL migration is applied.
      if (!mounted || _accountKey != user.id) return;
      setState(() => _isMarketplaceAdmin = false);
    }
  }

  Future<void> _showVipSubscriptionDialog() async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    final t = AppLocalizations(widget.locale);
    if (client == null || user == null) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(t.text('vipSubscription')),
          content: Text(t.text('signInRequired')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_formText('cancel')),
            ),
          ],
        ),
      );
      return;
    }

    await _refreshPaymentAndAdminState();

    // Existing accounts may predate the required name and phone fields.
    // Complete the profile before allowing a new VIP payment request.
    final currentUser = client.auth.currentUser;
    final metadata = currentUser?.userMetadata ?? const <String, dynamic>{};
    final profileName = (metadata['full_name'] ?? metadata['name'] ?? '').toString().trim();
    final profilePhone = (metadata['phone'] ?? currentUser?.phone ?? '').toString();
    if (!ProfileCompletionUtils.isComplete(name: profileName, phone: profilePhone)) {
      await _showProfileDialog();
      if (!mounted) return;
      final updatedUser = client.auth.currentUser;
      final updatedMetadata = updatedUser?.userMetadata ?? const <String, dynamic>{};
      final updatedName =
          (updatedMetadata['full_name'] ?? updatedMetadata['name'] ?? '').toString().trim();
      final updatedPhone =
          (updatedMetadata['phone'] ?? updatedUser?.phone ?? '').toString();
      if (!ProfileCompletionUtils.isComplete(name: updatedName, phone: updatedPhone)) {
        final language = widget.locale.languageCode;
        final message = language == 'ru'
            ? 'Для VIP-заявки заполните имя и номер телефона в профиле.'
            : language == 'uz'
                ? 'VIP arizasi uchun profilda ism va telefon raqamini to‘ldiring.'
                : language == 'tg'
                    ? 'Барои дархости VIP ном ва рақами телефонро дар профил пур кунед.'
                    : 'VIP өтүнмөсү үчүн профилге аты-жөнүңүздү жана телефон номериңизди жазыңыз.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
        return;
      }
    }

    String requestStatus = '';
    try {
      final rows = await client
          .from('vip_payment_requests')
          .select('status')
          .eq('user_id', user.id)
          .order('created_at', ascending: false)
          .limit(1);
      if (rows.isNotEmpty) requestStatus = rows.first['status']?.toString() ?? '';
    } catch (_) {
      // The request table becomes available after the VIP workflow migration.
    }
    if (!mounted) return;

    final referenceController = TextEditingController();
    PlatformFile? receiptFile;
    var submitting = false;
    String? errorText;
    final hasPaymentDetails = _mbankPhone.trim().isNotEmpty ||
        _paymentQrUrl.trim().isNotEmpty;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          scrollable: true,
          title: Text(t.text('vipSubscription')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.text('vipPrice').replaceAll('{price}', _vipPrice.toString()),
                    style: Theme.of(dialogContext).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (_mbankPhone.trim().isNotEmpty) ...[
                  Text(t.text('mbankNumber'),
                      style: Theme.of(dialogContext).textTheme.titleSmall),
                  Row(
                    children: [
                      Expanded(child: SelectableText(_mbankPhone)),
                      IconButton(
                        tooltip: t.text('copy'),
                        onPressed: () => Clipboard.setData(
                          ClipboardData(text: _mbankPhone),
                        ),
                        icon: const Icon(Icons.copy),
                      ),
                    ],
                  ),
                ],
                if (_paymentQrUrl.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(t.text('paymentQr'),
                      style: Theme.of(dialogContext).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Center(
                    child: Image.network(
                      _paymentQrUrl,
                      width: 220,
                      height: 220,
                      cacheWidth: 660,
                      cacheHeight: 660,
                      fit: BoxFit.contain,
                      loadingBuilder: (context, child, progress) => progress == null
                          ? child
                          : const SizedBox(
                              width: 220,
                              height: 220,
                              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                            ),
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.broken_image_outlined, size: 48),
                    ),
                  ),
                ],
                if (!hasPaymentDetails)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(t.text('paymentDetailsMissing')),
                  ),
                const SizedBox(height: 12),
                if (requestStatus == 'pending')
                  Text(t.text('requestPending'),
                      style: const TextStyle(fontWeight: FontWeight.bold))
                else if (requestStatus == 'approved')
                  Text(t.text('requestApproved'))
                else if (requestStatus == 'rejected')
                  Text(t.text('requestRejected')),
                if (requestStatus != 'pending') ...[
                  OutlinedButton.icon(
                    onPressed: submitting ? null : () async {
                      final picked = await FilePicker.platform.pickFiles(
                        type: FileType.custom,
                        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
                        withData: true,
                      );
                      if (picked != null && picked.files.isNotEmpty) {
                        final candidate = picked.files.single;
                        final validation = VipReceiptUtils.validationError(candidate.name, candidate.size);
                        setDialogState(() {
                          receiptFile = validation == null ? candidate : null;
                          errorText = validation == 'size'
                              ? t.text('receiptTooLarge')
                              : validation == 'type' ? t.text('receiptInvalidType') : null;
                        });
                      }
                    },
                    icon: const Icon(Icons.attach_file),
                    label: Text(receiptFile == null
                        ? t.text('attachReceipt')
                        : '${t.text('receiptSelected')}: ${receiptFile!.name}'),
                  ),
                  Text(t.text('receiptRequired'), style: Theme.of(dialogContext).textTheme.bodySmall),
                  TextField(
                    controller: referenceController,
                    maxLength: 120,
                    decoration: InputDecoration(
                      labelText: t.text('paymentReference'),
                      hintText: t.text('paymentReferenceHint'),
                    ),
                  ),
                ],
                if (errorText != null)
                  Text(errorText!, style: TextStyle(
                    color: Theme.of(dialogContext).colorScheme.error,
                  )),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(dialogContext),
              child: Text(_formText('cancel')),
            ),
            if (requestStatus != 'pending')
              FilledButton(
                onPressed: submitting || !hasPaymentDetails || receiptFile == null
                    ? null
                    : () async {
                        setDialogState(() {
                          submitting = true;
                          errorText = null;
                        });
                        try {
                          final file = receiptFile!;
                          final extension = VipReceiptUtils.extensionFor(file.name);
                          final validation = VipReceiptUtils.validationError(file.name, file.size);
                          if (validation != null) {
                            throw StateError(validation == 'size' ? 'RECEIPT_TOO_LARGE' : 'RECEIPT_INVALID_TYPE');
                          }
                          final bytes = file.bytes;
                          if (bytes == null || bytes.isEmpty) throw StateError('RECEIPT_FILE_READ_FAILED');
                          if (bytes.length > VipReceiptUtils.maxBytes) throw StateError('RECEIPT_TOO_LARGE');
                          final mimeType = VipReceiptUtils.contentTypeFor(extension);
                          final storagePath = '${user.id}/${DateTime.now().microsecondsSinceEpoch}.$extension';
                          await client.storage.from('vip-payment-receipts').uploadBinary(
                            storagePath,
                            bytes,
                            fileOptions: FileOptions(contentType: mimeType, upsert: false),
                          );
                          try {
                            await client.rpc(
                              'request_vip_subscription',
                              params: {
                                'p_payment_reference': referenceController.text.trim(),
                                'p_receipt_path': storagePath,
                              },
                            );
                          } catch (_) {
                            try {
                              await client.storage.from('vip-payment-receipts').remove([storagePath]);
                            } catch (_) {
                              // Preserve the original request error.
                            }
                            rethrow;
                          }
                          if (dialogContext.mounted) Navigator.pop(dialogContext);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(t.text('requestSubmitted'))),
                            );
                          }
                        } catch (error) {
                          final details = error is PostgrestException
                              ? error.message
                              : error.toString();
                          final alreadyPending = details.toLowerCase().contains('duplicate key') ||
                              details.contains('vip_payment_requests_one_pending_per_user');
                          setDialogState(() {
                            submitting = false;
                            errorText = details.contains('RECEIPT_TOO_LARGE')
                                ? t.text('receiptTooLarge')
                                : details.contains('RECEIPT_INVALID_TYPE')
                                    ? t.text('receiptInvalidType')
                                    : alreadyPending
                                        ? t.text('requestPending')
                                        : '${t.text('requestFailed')}\n$details';
                          });
                        }
                      },
                child: submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(t.text('sendVipRequest')),
              ),
          ],
        ),
      ),
    );
    referenceController.dispose();
  }

  Future<List<Map<String, dynamic>>> _loadAdminVipRequests() async {
    final raw = await _supabaseClient!.rpc('admin_list_vip_payment_requests');
    if (raw is! List) return const [];
    return raw.map((row) => Map<String, dynamic>.from(row as Map)).where((row) => row['request_status']?.toString() != 'approved').toList();
  }

  Future<List<Map<String, dynamic>>> _loadAdminActiveVipMembers() async {
    final raw = await _supabaseClient!.rpc('admin_list_active_vip_members');
    if (raw is! List) return const [];
    return raw.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadAdminRegularUsers() async {
    final raw = await _supabaseClient!.rpc('admin_list_regular_users');
    if (raw is! List) return const [];
    return raw.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadAdminModerationActions() async {
    final raw = await _supabaseClient!.rpc('admin_list_moderation_actions');
    if (raw is! List) return const [];
    return raw.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

  Future<String?> _askAdminActionReason(String actionKey) async {
    final controller = TextEditingController();
    final t = AppLocalizations(widget.locale);
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(t.text(actionKey)),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 500,
          maxLines: 3,
          decoration: InputDecoration(labelText: t.text('moderationReason')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_formText('cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().length >= 3) {
                Navigator.pop(dialogContext, controller.text.trim());
              }
            },
            child: Text(t.text('confirmAction')),
          ),
        ],
      ),
    );
    controller.dispose();
    return reason;
  }

  Future<bool> _confirmAdminUserDeletion(
    String userId,
    String name,
    String email,
  ) async {
    final t = AppLocalizations(widget.locale);
    final identity = [name.trim(), email.trim()].where((value) => value.isNotEmpty).join('\\n');
    return await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(t.text('deleteUser')),
        content: Text(
          '${identity.isEmpty ? t.text('unknownUser') : identity}\\n\\n${t.text('confirmDeleteUser')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_formText('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(t.text('deleteUser')),
          ),
        ],
      ),
    ) ?? false;
  }

  Future<String?> _askUserRestrictionReason() async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(AppLocalizations(widget.locale).text('blockUser')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 500,
          maxLines: 3,
          decoration: InputDecoration(labelText: AppLocalizations(widget.locale).text('restrictionReason')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(_formText('cancel'))),
          FilledButton(
            onPressed: () { if (controller.text.trim().length >= 3) Navigator.pop(dialogContext, controller.text.trim()); },
            child: Text(AppLocalizations(widget.locale).text('confirmBlock')),
          ),
        ],
      ),
    );
    controller.dispose();
    return reason;
  }

  Future<bool> _confirmUserUnblock() async => await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(AppLocalizations(widget.locale).text('unblockUser')),
          content: Text(AppLocalizations(widget.locale).text('confirmUnblockUser')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(_formText('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(AppLocalizations(widget.locale).text('unblockUser'))),
          ],
        ),
      ) ?? false;

  Widget _adminInfoRow(IconData icon, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
  }

  Future<void> _showAdminModerationLog() async {
    final client = _supabaseClient;
    if (client == null || !_isMarketplaceAdmin) return;
    final t = AppLocalizations(widget.locale);
    var loading = true;
    var started = false;
    String? error;
    var entries = <Map<String, dynamic>>[];

    Future<void> load(void Function(void Function()) update) async {
      update(() { loading = true; error = null; });
      try {
        final raw = await client.rpc('admin_list_moderation_actions');
        entries = raw is List
            ? raw.map((row) => Map<String, dynamic>.from(row as Map)).toList()
            : <Map<String, dynamic>>[];
      } catch (exception) {
        error = exception.toString();
      } finally {
        update(() => loading = false);
      }
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          if (!started) {
            started = true;
            Future.microtask(() => load(setDialogState));
          }
          return Scaffold(
            appBar: AppBar(
              title: Text(t.text('adminModerationLog')),
              actions: [
                IconButton(
                  tooltip: t.text('refreshRequests'),
                  onPressed: loading ? null : () => load(setDialogState),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            body: SafeArea(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text('${t.text('requestFailed')}\n$error', textAlign: TextAlign.center),
                          ),
                        )
                      : entries.isEmpty
                          ? Center(child: Text(t.text('adminModerationLogEmpty')))
                          : ListView.separated(
                              padding: const EdgeInsets.all(12),
                              itemCount: entries.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final item = entries[index];
                                final deleted = item['action']?.toString() == 'user_deleted';
                                final actor = item['actor_name']?.toString() ?? '';
                                final actorEmail = item['actor_email']?.toString() ?? '';
                                final target = item['target_name']?.toString() ?? '';
                                final targetEmail = item['target_email']?.toString() ?? '';
                                final reason = item['reason']?.toString() ?? '';
                                return Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Icon(
                                              deleted ? Icons.person_remove_outlined : Icons.workspace_premium_outlined,
                                              color: deleted ? Colors.red : Theme.of(context).colorScheme.primary,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                t.text(deleted ? 'auditUserDeleted' : 'auditVipRevoked'),
                                                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        _adminInfoRow(Icons.admin_panel_settings_outlined, '${t.text('auditAdministrator')}: ${actor.isEmpty ? t.text('unknownUser') : actor}'),
                                        if (actorEmail.isNotEmpty) _adminInfoRow(Icons.email_outlined, actorEmail),
                                        _adminInfoRow(Icons.person_outline, '${t.text('auditTargetUser')}: ${target.isEmpty ? t.text('unknownUser') : target}'),
                                        if (targetEmail.isNotEmpty) _adminInfoRow(Icons.alternate_email, targetEmail),
                                        _adminInfoRow(Icons.info_outline, '${t.text('moderationReason')}: $reason'),
                                        _adminInfoRow(Icons.schedule, _formatMessageTime(item['created_at'])),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showAdminConversationMessages(Map<String, dynamic> conversation) async {
    final client = _supabaseClient;
    if (client == null || !_isMarketplaceAdmin) return;
    final conversationId = conversation['conversation_id']?.toString() ?? '';
    if (conversationId.isEmpty) return;
    final t = AppLocalizations(widget.locale);
    try {
      final raw = await client.rpc(
        'admin_read_marketplace_conversation',
        params: {'p_conversation_id': conversationId},
      );
      final messages = raw is List
          ? raw.map((row) => Map<String, dynamic>.from(row as Map)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      final buyerId = conversation['buyer_id']?.toString() ?? '';
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  conversation['listing_title']?.toString().isNotEmpty == true
                      ? conversation['listing_title'].toString()
                      : t.text('adminConversations'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${conversation['buyer_name'] ?? ''} ↔ ${conversation['seller_name'] ?? ''}',
                  style: Theme.of(dialogContext).textTheme.labelSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          body: SafeArea(
            child: messages.isEmpty
                ? Center(child: Text(_formText('chatEmpty')))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final message = messages[index];
                      final fromBuyer = message['sender_id']?.toString() == buyerId;
                      final sender = message['sender_name']?.toString() ?? '';
                      return Align(
                        alignment: fromBuyer ? Alignment.centerLeft : Alignment.centerRight,
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth: ChatMessageUtils.bubbleMaxWidth(MediaQuery.sizeOf(context).width),
                          ),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                          decoration: BoxDecoration(
                            color: fromBuyer
                                ? Theme.of(context).colorScheme.surfaceContainerHighest
                                : Theme.of(context).colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(sender, style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              SelectableText(message['body']?.toString() ?? ''),
                              const SizedBox(height: 4),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Text(
                                  _formatMessageTime(message['created_at']),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${t.text('requestFailed')}\n$error')),
        );
      }
    }
  }

  Future<void> _showAdminConversations() async {
    final client = _supabaseClient;
    if (client == null || !_isMarketplaceAdmin) return;
    final t = AppLocalizations(widget.locale);
    var loading = true;
    var initialLoadStarted = false;
    String? error;
    var conversations = <Map<String, dynamic>>[];
    String filter = 'all';

    Future<void> loadConversations(void Function(void Function()) update) async {
      update(() { loading = true; error = null; });
      try {
        final raw = await client.rpc('admin_list_marketplace_conversations');
        conversations = raw is List
            ? raw.map((row) => Map<String, dynamic>.from(row as Map)).toList()
            : <Map<String, dynamic>>[];
      } catch (exception) {
        error = exception.toString();
      } finally {
        update(() => loading = false);
      }
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final visible = conversations.where((conversation) {
            final vip = conversation['buyer_is_vip'] == true || conversation['seller_is_vip'] == true;
            return filter == 'all' || (filter == 'vip' ? vip : !vip);
          }).toList();
          if (!initialLoadStarted) {
            initialLoadStarted = true;
            Future.microtask(() => loadConversations(setDialogState));
          }
          return Scaffold(
            appBar: AppBar(
              title: Text(t.text('adminConversations')),
              actions: [
                IconButton(
                  tooltip: t.text('refreshRequests'),
                  onPressed: loading ? null : () => loadConversations(setDialogState),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            body: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    child: SegmentedButton<String>(
                      segments: [
                        ButtonSegment(value: 'all', label: Text(t.text('allConversations'))),
                        ButtonSegment(value: 'regular', label: Text(t.text('regularConversations'))),
                        ButtonSegment(value: 'vip', label: Text(t.text('vipConversations'))),
                      ],
                      selected: {filter},
                      onSelectionChanged: loading
                          ? null
                          : (selection) => setDialogState(() => filter = selection.first),
                    ),
                  ),
                  if (loading) const LinearProgressIndicator(),
                  if (error != null)
                    Expanded(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text('${t.text('requestFailed')}\n$error', textAlign: TextAlign.center),
                        ),
                      ),
                    )
                  else if (!loading && visible.isEmpty)
                    Expanded(child: Center(child: Text(t.text('noConversations'))))
                  else
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                        itemCount: visible.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final item = visible[index];
                          final buyerVip = item['buyer_is_vip'] == true;
                          final sellerVip = item['seller_is_vip'] == true;
                          final vip = buyerVip || sellerVip;
                          final buyerName = item['buyer_name']?.toString() ?? '';
                          final sellerName = item['seller_name']?.toString() ?? '';
                          final last = item['last_message']?.toString() ?? '';
                          return Card(
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              leading: CircleAvatar(
                                child: Icon(vip ? Icons.workspace_premium_outlined : Icons.forum_outlined),
                              ),
                              title: Text(
                                item['listing_title']?.toString().isNotEmpty == true
                                    ? item['listing_title'].toString()
                                    : t.text('adminConversations'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 3),
                                  Text('${t.text('buyerLabel')}: $buyerName${buyerVip ? ' • VIP' : ''}'),
                                  Text('${t.text('sellerLabel')}: $sellerName${sellerVip ? ' • VIP' : ''}'),
                                  if (last.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(last, maxLines: 2, overflow: TextOverflow.ellipsis),
                                  ],
                                  if (item['last_message_at'] != null)
                                    Text(
                                      _formatMessageTime(item['last_message_at']),
                                      style: Theme.of(context).textTheme.labelSmall,
                                    ),
                                ],
                              ),
                              isThreeLine: true,
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => _showAdminConversationMessages(item),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showDispatcherCabinet() async {
    final client = _supabaseClient;
    if (client == null || client.auth.currentUser == null) return;
    await _refreshPaymentAndAdminState();
    if (!_isMarketplaceAdmin || !mounted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations(widget.locale).text('adminRequired'))),
        );
      }
      return;
    }

    final phoneController = TextEditingController(text: _mbankPhone);
    final priceController = TextEditingController(text: _vipPrice.toString());
    var qrUrl = _paymentQrUrl;
    var requests = <Map<String, dynamic>>[];
    var activeVipMembers = <Map<String, dynamic>>[];
    var regularUsers = <Map<String, dynamic>>[];
    var busy = false;
    String? feedback;
    final t = AppLocalizations(widget.locale);
    try {
      requests = await _loadAdminVipRequests();
      regularUsers = await _loadAdminRegularUsers();
      try {
        activeVipMembers = await _loadAdminActiveVipMembers();
      } catch (error) {
        // Keep the rest of the admin cabinet usable if the VIP-members RPC
        // has not yet been installed in the Supabase project.
        feedback = '${t.text('requestFailed')}\n$error';
      }
    } catch (_) {
      feedback = t.text('requestFailed');
    }
    if (!mounted) {
      phoneController.dispose();
      priceController.dispose();
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          insetPadding: EdgeInsets.zero,
          constraints: BoxConstraints.tight(MediaQuery.sizeOf(dialogContext)),
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          scrollable: true,
          title: Text(t.text('dispatcherCabinet')),
          content: SizedBox(
            width: double.infinity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.history)),
                    title: Text(t.text('adminModerationLog')),
                    subtitle: Text(t.text('adminModerationLogHint')),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: busy ? null : _showAdminModerationLog,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.forum_outlined)),
                    title: Text(t.text('adminConversations')),
                    subtitle: Text(t.text('adminConversationsHint')),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: busy ? null : _showAdminConversations,
                  ),
                ),
                const SizedBox(height: 12),
                Text(t.text('paymentSettings'),
                    style: Theme.of(dialogContext).textTheme.titleMedium),
                const SizedBox(height: 8),
                TextField(
                  controller: priceController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: t.text('vipPriceLabel')),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(labelText: t.text('mbankNumber')),
                ),
                const SizedBox(height: 12),
                if (qrUrl.isNotEmpty)
                  Center(
                    child: Image.network(
                      qrUrl,
                      width: 180,
                      height: 180,
                      cacheWidth: 540,
                      cacheHeight: 540,
                      fit: BoxFit.contain,
                      loadingBuilder: (context, child, progress) => progress == null
                          ? child
                          : const SizedBox(
                              width: 180,
                              height: 180,
                              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                            ),
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.broken_image_outlined, size: 42),
                    ),
                  )
                else
                  Text(t.text('qrMissing')),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              final picked = await ImagePicker().pickImage(
                                source: ImageSource.gallery,
                                imageQuality: 85,
                                maxWidth: 1400,
                              );
                              if (picked == null) return;
                              setDialogState(() => busy = true);
                              try {
                                final mime = picked.mimeType ??
                                    (picked.name.toLowerCase().endsWith('.png')
                                        ? 'image/png'
                                        : picked.name.toLowerCase().endsWith('.webp')
                                            ? 'image/webp'
                                            : 'image/jpeg');
                                await client.storage.from('vip-payment-qr').uploadBinary(
                                  'current-qr',
                                  await picked.readAsBytes(),
                                  fileOptions: FileOptions(contentType: mime, upsert: true),
                                );
                                final uploadedUrl = client.storage
                                    .from('vip-payment-qr')
                                    .getPublicUrl('current-qr');
                                qrUrl = uploadedUrl + '?v=' +
                                    DateTime.now().millisecondsSinceEpoch.toString();
                                setDialogState(() {
                                  busy = false;
                                  feedback = null;
                                });
                              } catch (_) {
                                setDialogState(() {
                                  busy = false;
                                  feedback = t.text('requestFailed');
                                });
                              }
                            },
                      icon: const Icon(Icons.upload_file),
                      label: Text(t.text('selectQr')),
                    ),
                    if (qrUrl.isNotEmpty)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () async {
                                setDialogState(() => busy = true);
                                try {
                                  await client.storage.from('vip-payment-qr').remove(['current-qr']);
                                  qrUrl = '';
                                  await client.rpc(
                                    'admin_update_vip_payment_settings',
                                    params: {
                                      'p_mbank_phone': phoneController.text.trim(),
                                      'p_qr_image_url': '',
                                      'p_vip_price': num.tryParse(priceController.text.trim()) ?? _vipPrice,
                                    },
                                  );
                                  if (mounted) setState(() => _paymentQrUrl = '');
                                  setDialogState(() {
                                    busy = false;
                                    feedback = t.text('settingsSaved');
                                  });
                                } catch (_) {
                                  setDialogState(() {
                                    busy = false;
                                    feedback = t.text('requestFailed');
                                  });
                                }
                              },
                        child: Text(t.text('removeQr')),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final parsedVipPrice = num.tryParse(priceController.text.trim());
                          if (parsedVipPrice == null ||
                              parsedVipPrice <= 0 ||
                              parsedVipPrice > 10000000) {
                            setDialogState(() {
                              feedback = t.text('invalidVipPrice');
                            });
                            return;
                          }
                          setDialogState(() => busy = true);
                          try {
                            await client.rpc(
                              'admin_update_vip_payment_settings',
                              params: {
                                'p_mbank_phone': phoneController.text.trim(),
                                'p_qr_image_url': qrUrl,
                                'p_vip_price': parsedVipPrice,
                              },
                            );
                            if (mounted) {
                              setState(() {
                                _mbankPhone = phoneController.text.trim();
                                _paymentQrUrl = qrUrl;
                                _vipPrice = parsedVipPrice;
                              });
                            }
                            setDialogState(() {
                              busy = false;
                              feedback = t.text('settingsSaved');
                            });
                          } catch (_) {
                            setDialogState(() {
                              busy = false;
                              feedback = t.text('requestFailed');
                            });
                          }
                        },
                  icon: const Icon(Icons.save_outlined),
                  label: Text(t.text('saveSettings')),
                ),
                if (feedback != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(feedback!),
                  ),
                const Divider(height: 28),
                Row(
                  children: [
                    Expanded(
                      child: Text(t.text('vipRequests'),
                          style: Theme.of(dialogContext).textTheme.titleMedium),
                    ),
                    IconButton(
                      tooltip: t.text('refreshRequests'),
                      onPressed: busy
                          ? null
                          : () async {
                              setDialogState(() => busy = true);
                              try {
                                requests = await _loadAdminVipRequests();
                                regularUsers = await _loadAdminRegularUsers();
                                try {
                                  activeVipMembers = await _loadAdminActiveVipMembers();
                                } catch (error) {
                                  setDialogState(() {
                                    busy = false;
                                    feedback = '${t.text('requestFailed')}\n$error';
                                  });
                                  return;
                                }
                                setDialogState(() {
                                  busy = false;
                                  feedback = null;
                                });
                              } catch (error) {
                                setDialogState(() {
                                  busy = false;
                                  feedback = '${t.text('requestFailed')}\n$error';
                                });
                              }
                            },
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (requests.isEmpty)
                  Text(t.text('noVipRequests'))
                else
                  ...requests.map((request) {
                    final status = request['request_status']?.toString() ?? '';
                    final requestId = request['request_id']?.toString() ?? '';
                    final requesterId = request['requester_id']?.toString() ?? '';
                    final requesterName = request['requester_name']?.toString().trim() ?? '';
                    final requesterEmail = request['requester_email']?.toString().trim() ?? '';
                    final reference = request['payment_reference']?.toString() ?? '';
                    final requesterPhone = request['requester_phone']?.toString().trim() ?? '';
                    final receiptPath = request['receipt_path']?.toString().trim() ?? '';
                    final created = DateTime.tryParse(request['requested_at']?.toString() ?? '');
                    final shortRequester = requesterId.length > 8
                        ? requesterId.substring(0, 8)
                        : requesterId;
                    final statusLabel = status == 'pending'
                        ? t.text('statusPending')
                        : status == 'approved'
                            ? t.text('statusApproved')
                            : status == 'rejected'
                                ? t.text('statusRejected')
                                : status;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CircleAvatar(
                                  child: Icon(receiptPath.isEmpty
                                      ? Icons.person_outline
                                      : Icons.receipt_long_outlined),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        requesterName.isNotEmpty && requesterName != requesterEmail
                                            ? requesterName
                                            : requesterEmail.isNotEmpty
                                                ? requesterEmail
                                                : t.text('unknownUser'),
                                        style: Theme.of(dialogContext).textTheme.titleMedium,
                                      ),
                                      if (requesterEmail.isNotEmpty)
                                        SelectableText(requesterEmail),
                                      if (requesterPhone.isNotEmpty)
                                        SelectableText(requesterPhone),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Chip(label: Text(statusLabel)),
                              ],
                            ),
                            const Divider(height: 22),
                            if (reference.isNotEmpty)
                              _adminInfoRow(Icons.confirmation_number_outlined,
                                  t.text('paymentReference') + ': ' + reference),
                            if (created != null)
                              _adminInfoRow(Icons.calendar_today_outlined,
                                  t.text('requestDate') + ': ' + _formatDate(created)),
                            if (requesterId.isNotEmpty)
                              _adminInfoRow(Icons.fingerprint,
                                  t.text('accountId') + ': ' + shortRequester),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (receiptPath.isNotEmpty)
                                  OutlinedButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            try {
                                              final url = await client.storage
                                                  .from('vip-payment-receipts')
                                                  .createSignedUrl(receiptPath, 300);
                                              await launchUrl(Uri.parse(url),
                                                  mode: LaunchMode.externalApplication);
                                            } catch (error) {
                                              if (dialogContext.mounted) {
                                                setDialogState(() => feedback =
                                                    t.text('requestFailed') + '\n' + error.toString());
                                              }
                                            }
                                          },
                                    icon: const Icon(Icons.open_in_new),
                                    label: Text(t.text('openReceipt')),
                                  )
                                else
                                  Chip(
                                    avatar: const Icon(Icons.info_outline, size: 18),
                                    label: Text(t.text('receiptUnavailable')),
                                  ),
                                if (status == 'pending') ...[
                                  FilledButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            setDialogState(() => busy = true);
                                            try {
                                              await client.rpc(
                                                'admin_approve_vip_subscription',
                                                params: {'p_request_id': requestId},
                                              );
                                              requests = await _loadAdminVipRequests();
                                               activeVipMembers = await _loadAdminActiveVipMembers();
                                               regularUsers = await _loadAdminRegularUsers();
                                              setDialogState(() {
                                                busy = false;
                                                feedback = t.text('requestApproved');
                                              });
                                            } catch (error) {
                                              setDialogState(() {
                                                busy = false;
                                                feedback = '${t.text('requestFailed')}\n$error';
                                              });
                                            }
                                          },
                                    icon: const Icon(Icons.check_circle_outline),
                                    label: Text(t.text('approve')),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            setDialogState(() => busy = true);
                                            try {
                                              await client.rpc(
                                                'admin_reject_vip_subscription',
                                                params: {
                                                  'p_request_id': requestId,
                                                  'p_admin_note': '',
                                                },
                                              );
                                              requests = await _loadAdminVipRequests();
                                              setDialogState(() {
                                                busy = false;
                                                feedback = t.text('requestRejected');
                                              });
                                            } catch (error) {
                                              setDialogState(() {
                                                busy = false;
                                                feedback = '${t.text('requestFailed')}\n$error';
                                              });
                                            }
                                          },
                                    icon: const Icon(Icons.cancel_outlined),
                                    label: Text(t.text('reject')),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                const Divider(height: 28),
                ExpansionTile(
                  initiallyExpanded: true,
                  leading: const Icon(Icons.workspace_premium_outlined),
                  title: Text('${t.text('activeVipMembers')} (${activeVipMembers.length})'),
                  children: activeVipMembers.isEmpty
                      ? [ListTile(title: Text(t.text('noActiveVipMembers')))]
                      : activeVipMembers.map((member) {
                          final userId = member['user_id']?.toString() ?? '';
                          final name = member['full_name']?.toString().trim() ?? '';
                          final email = member['email']?.toString().trim() ?? '';
                          final phone = member['phone']?.toString().trim() ?? '';
                          final until = DateTime.tryParse(member['vip_until']?.toString() ?? '');
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const CircleAvatar(
                                        child: Icon(Icons.workspace_premium, color: Color(0xFFB88719)),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              name.isEmpty ? t.text('unknownUser') : name,
                                              style: Theme.of(dialogContext).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                              softWrap: true,
                                            ),
                                            if (email.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              SelectableText(email),
                                            ],
                                            if (phone.isNotEmpty) ...[
                                              const SizedBox(height: 3),
                                              SelectableText(phone),
                                            ],
                                            if (until != null) ...[
                                              const SizedBox(height: 3),
                                              Text('${t.text('vipUntil')}: ${_formatDate(until)}'),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      FilledButton.tonalIcon(
                                        onPressed: busy || userId.isEmpty ? null : () async {
                                          final confirmed = await showDialog<bool>(
                                            context: dialogContext,
                                            builder: (confirmContext) => AlertDialog(
                                              title: Text(t.text('revokeVip')),
                                              content: Text(t.text('confirmRevokeVip')),
                                              actions: [
                                                TextButton(onPressed: () => Navigator.pop(confirmContext, false), child: Text(_formText('cancel'))),
                                                FilledButton(onPressed: () => Navigator.pop(confirmContext, true), child: Text(t.text('revokeVip'))),
                                              ],
                                            ),
                                          );
                                          if (confirmed != true) return;
                                          final moderationReason = await _askAdminActionReason('revokeVip');
                                          if (moderationReason == null) return;
                                          setDialogState(() => busy = true);
                                          try {
                                            await client.rpc('admin_revoke_vip_subscription', params: {
                                              'p_user_id': userId,
                                              'p_reason': moderationReason,
                                            });
                                            activeVipMembers = await _loadAdminActiveVipMembers();
                                            regularUsers = await _loadAdminRegularUsers();
                                            setDialogState(() { busy = false; feedback = t.text('vipRevoked'); });
                                          } catch (error) {
                                            setDialogState(() { busy = false; feedback = '${t.text('requestFailed')}\n$error'; });
                                          }
                                        },
                                        icon: const Icon(Icons.workspace_premium_outlined),
                                        label: Text(t.text('revokeVip')),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: busy || userId.isEmpty ? null : () async {
                                          final moderationReason = await _askAdminActionReason('deleteUser');
                                          if (moderationReason == null) return;
                                          final confirmed = await _confirmAdminUserDeletion(userId, name, email);
                                          if (!confirmed) return;
                                          setDialogState(() => busy = true);
                                          try {
                                            await client.rpc('admin_delete_user', params: {
                                              'p_user_id': userId,
                                              'p_reason': moderationReason,
                                            });
                                            activeVipMembers = await _loadAdminActiveVipMembers();
                                            regularUsers = await _loadAdminRegularUsers();
                                            setDialogState(() { busy = false; feedback = t.text('userDeleted'); });
                                          } catch (error) {
                                            setDialogState(() { busy = false; feedback = '${t.text('requestFailed')}\n$error'; });
                                          }
                                        },
                                        icon: const Icon(Icons.delete_outline, color: Colors.red),
                                        label: Text(t.text('deleteUser')),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                ),
                const Divider(height: 12),
                ExpansionTile(
                  leading: const Icon(Icons.people_alt_outlined),
                  title: Text('${t.text('regularUsers')} (${regularUsers.length})'),
                  children: regularUsers.isEmpty
                      ? [ListTile(title: Text(t.text('noRegularUsers')))]
                      : regularUsers.map((member) {
                          final userId = member['user_id']?.toString() ?? '';
                          final name = member['full_name']?.toString().trim() ?? '';
                          final email = member['email']?.toString().trim() ?? '';
                          final phone = member['phone']?.toString().trim() ?? '';
                          final blocked = member['is_blocked'] == true;
                          final reason = member['restriction_reason']?.toString().trim() ?? '';
                          final created = DateTime.tryParse(member['created_at']?.toString() ?? '');
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              isThreeLine: true,
                              leading: CircleAvatar(child: Icon(blocked ? Icons.block : Icons.person_outline)),
                              title: Text(name.isEmpty ? t.text('unknownUser') : name),
                              subtitle: Text([
                                if (email.isNotEmpty) email,
                                if (phone.isNotEmpty) phone,
                                if (created != null) '${t.text('registeredAt')}: ${_formatDate(created)}',
                                if (blocked) '${t.text('blockedStatus')}: $reason',
                              ].join('\n')),
                              trailing: Wrap(
                                spacing: 2,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  TextButton(
                                    onPressed: busy || userId.isEmpty ? null : () async {
                                      String? restrictionReason;
                                      if (!blocked) {
                                        restrictionReason = await _askUserRestrictionReason();
                                        if (restrictionReason == null || restrictionReason.trim().length < 3) return;
                                      } else if (!await _confirmUserUnblock()) {
                                        return;
                                      }
                                      setDialogState(() => busy = true);
                                      try {
                                        await client.rpc('admin_set_user_access', params: {
                                          'p_user_id': userId,
                                          'p_blocked': !blocked,
                                          'p_reason': restrictionReason ?? '',
                                        });
                                        regularUsers = await _loadAdminRegularUsers();
                                        setDialogState(() { busy = false; feedback = t.text(blocked ? 'userUnblocked' : 'userBlocked'); });
                                      } catch (error) {
                                        setDialogState(() { busy = false; feedback = '${t.text('requestFailed')}\n$error'; });
                                      }
                                    },
                                    child: Text(t.text(blocked ? 'unblockUser' : 'blockUser')),
                                  ),
                                  IconButton(
                                    tooltip: t.text('deleteUser'),
                                    onPressed: busy || userId.isEmpty ? null : () async {
                                      final moderationReason = await _askAdminActionReason('deleteUser');
                                      if (moderationReason == null) return;
                                      final confirmed = await _confirmAdminUserDeletion(userId, name, email);
                                      if (!confirmed) return;
                                      setDialogState(() => busy = true);
                                      try {
                                        await client.rpc('admin_delete_user', params: {
                                          'p_user_id': userId,
                                          'p_reason': moderationReason,
                                        });
                                        activeVipMembers = await _loadAdminActiveVipMembers();
                                        regularUsers = await _loadAdminRegularUsers();
                                        setDialogState(() { busy = false; feedback = t.text('userDeleted'); });
                                      } catch (error) {
                                        setDialogState(() { busy = false; feedback = '${t.text('requestFailed')}\n$error'; });
                                      }
                                    },
                                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_formText('cancel')),
            ),
          ],
        ),
      ),
    );
    phoneController.dispose();
  }

  Future<void> _showMyListingsCabinet() async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    List<_MarketListing> mine = [];
    var loadFailed = false;
    if (client != null && user != null) {
      try {
        final rows = await client
            .from('listings')
            .select()
            .eq('user_id', user.id)
            .or('expires_at.is.null,expires_at.gt.${DateTime.now().toUtc().toIso8601String()}')
            .order('created_at', ascending: false);
        mine = (rows as List).map((row) => _MarketListing.fromJson(Map<String, dynamic>.from(row as Map))).toList();
      } catch (_) {
        // Never show locally cached listings as if they belonged to this account.
        mine = [];
        loadFailed = true;
      }
    } else {
      mine = _listings;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_formText('cabinet')),
        content: SizedBox(
          width: 560,
          child: mine.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.inventory_2_outlined,
                        size: 54,
                        color: Theme.of(dialogContext).colorScheme.primary,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        loadFailed
                            ? (widget.locale.languageCode == 'ru'
                                ? 'Не удалось загрузить ваши объявления. Проверьте интернет и попробуйте ещё раз.'
                                : widget.locale.languageCode == 'uz'
                                    ? 'E’lonlaringizni yuklab bo‘lmadi. Internetni tekshirib, qayta urinib ko‘ring.'
                                    : widget.locale.languageCode == 'tg'
                                        ? 'Боргирии эълонҳои шумо имкон нашуд. Интернетро санҷида, дубора кӯшиш кунед.'
                                        : 'Жарыяларыңызды жүктөө мүмкүн болгон жок. Интернетти текшерип, кайра аракет кылыңыз.')
                            : _guideText('emptyCabinet'),
                        textAlign: TextAlign.center,
                        style: Theme.of(dialogContext).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 18),
                      if (loadFailed)
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            _showMyListingsCabinet();
                          },
                          icon: const Icon(Icons.refresh),
                          label: Text(
                            widget.locale.languageCode == 'ru'
                                ? 'Повторить загрузку'
                                : widget.locale.languageCode == 'uz'
                                    ? 'Qayta yuklash'
                                    : widget.locale.languageCode == 'tg'
                                        ? 'Аз нав боргирӣ кардан'
                                        : 'Кайра жүктөө',
                          ),
                        )
                      else
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            _showAddListingDialog();
                          },
                          icon: const Icon(Icons.add),
                          label: Text(
                            widget.locale.languageCode == 'ru'
                                ? 'Создать первое объявление'
                                : widget.locale.languageCode == 'uz'
                                    ? 'Birinchi e’lonni joylashtirish'
                                    : widget.locale.languageCode == 'tg'
                                        ? 'Эълони аввалро ҷойгир кунед'
                                        : 'Биринчи жарыяны жайгаштыруу',
                          ),
                        ),
                    ],
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: mine.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final listing = mine[index];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: listing.photoUrls.isNotEmpty
                                      ? Image.network(
                                          listing.photoUrls.first,
                                          width: 76,
                                          height: 76,
                                          cacheWidth: 228,
                                          cacheHeight: 228,
                                          fit: BoxFit.contain,
                                          loadingBuilder: (context, child, progress) =>
                                              progress == null
                                                  ? child
                                                  : Container(
                                                      width: 76,
                                                      height: 76,
                                                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                                      child: const Center(
                                                        child: CircularProgressIndicator(strokeWidth: 2),
                                                      ),
                                                    ),
                                          errorBuilder: (_, __, ___) => Container(
                                            width: 76,
                                            height: 76,
                                            color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                            child: const Icon(Icons.broken_image_outlined),
                                          ),
                                        )
                                      : Container(
                                          width: 76,
                                          height: 76,
                                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                          child: const Icon(Icons.inventory_2_outlined, size: 30),
                                        ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        listing.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context).textTheme.titleMedium,
                                      ),
                                      if (_isVipSeller(listing)) ...[
                                        const SizedBox(height: 5),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            _vipBadge('vipListingBadge'),
                                          ],
                                        ),
                                      ],
                                      const SizedBox(height: 5),
                                      Text(
                                        '${ListingSearchUtils.formatPrice(listing.price)} ${listing.currency}',
                                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: Theme.of(context).colorScheme.primary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(AppLocalizations(widget.locale).text(listing.category)),
                                      if (listing.createdAt != null)
                                        Text(
                                          '${_formText('publishedAt')}: ${_formatDate(listing.createdAt!)}',
                                          style: Theme.of(context).textTheme.bodySmall,
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () {
                                    Navigator.pop(dialogContext);
                                    _showListingDetails(listing);
                                  },
                                  icon: const Icon(Icons.visibility_outlined),
                                  label: Text(widget.locale.languageCode == 'ru'
                                      ? 'Просмотреть'
                                      : widget.locale.languageCode == 'uz'
                                          ? 'Ko‘rish'
                                          : widget.locale.languageCode == 'tg'
                                              ? 'Дидан'
                                              : 'Көрүү'),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: () {
                                    Navigator.pop(dialogContext);
                                    _showAddListingDialog(existing: listing);
                                  },
                                  icon: const Icon(Icons.edit_outlined),
                                  label: Text(_formText('edit')),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_formText('cancel')),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshMarketplace() async {
    if (!mounted || _isLoading) return;
    // Keep the current feed visible while refreshing; replace it only after
    // the cloud response arrives so a weak connection does not blank the page.
    setState(() => _isLoading = true);
    await _loadListings();
    await _refreshVipStatus();
    await _refreshPaymentAndAdminState();
  }

  Future<void> _loadListings({String? accountKey}) async {
    final requestedAccountKey = accountKey ?? _accountKey;
    final listingsKey = 'market_listings_v1_$requestedAccountKey';
    final favoritesKey = 'market_favorites_v1_$requestedAccountKey';
    if (requestedAccountKey != _accountKey) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!mounted || requestedAccountKey != _accountKey) return;
      _favoriteIds
        ..clear()
        ..addAll(preferences.getStringList(favoritesKey) ?? const []);

      // A damaged local cache must not prevent a fresh cloud load.
      final saved = preferences.getString(listingsKey);
      if (saved != null) {
        try {
          final decoded = jsonDecode(saved) as List<dynamic>;
          final byId = <String, _MarketListing>{};
          for (final item in decoded) {
            if (item is! Map) continue;
            final listing = _MarketListing.fromJson(Map<String, dynamic>.from(item));
            byId[listing.id] = listing;
          }
          if (!mounted || requestedAccountKey != _accountKey) return;
          setState(() {
            _listings
              ..clear()
              ..addAll(byId.values);
          });
        } catch (_) {
          // Ignore only the broken cache entry and continue to the cloud.
        }
      }
      final client = _supabaseClient;
      if (client?.auth.currentUser?.id == requestedAccountKey) {
        try {
          final rows = await client!
              .from('listings')
              .select()
              .or('expires_at.is.null,expires_at.gt.${DateTime.now().toUtc().toIso8601String()}')
              .order('created_at', ascending: false);
          final byId = <String, _MarketListing>{};
          for (final row in rows as List) {
            final listing = _MarketListing.fromJson(Map<String, dynamic>.from(row as Map));
            byId[listing.id] = listing;
          }
          if (!mounted || requestedAccountKey != _accountKey) return;
          setState(() {
            _listings
              ..clear()
              ..addAll(byId.values);
            _favoriteIds.removeWhere((id) => !byId.containsKey(id));
          });
          await _saveListings(accountKey: requestedAccountKey);
          await _saveFavorites(accountKey: requestedAccountKey);
        } catch (_) {
          // Keep the last valid cache when the cloud is temporarily unavailable.
        }
      }
    } catch (_) {
      // A storage failure must not prevent the marketplace from opening.
    } finally {
      if (mounted && requestedAccountKey == _accountKey) {
        setState(() => _isLoading = false);
      }
    }
    if (mounted && requestedAccountKey == _accountKey) {
      await _refreshVipSellerIds();
    }
  }

  Future<bool> _saveListings({String? accountKey}) async {
    final targetAccountKey = accountKey ?? _accountKey;
    final snapshot = _listings.map((listing) => listing.toJson()).toList();
    try {
      final preferences = await SharedPreferences.getInstance();
      return await preferences.setString(
        'market_listings_v1_$targetAccountKey',
        jsonEncode(snapshot),
      );
    } catch (_) {
      return false;
    }
  }
  Future<bool> _saveListingToCloud(
    _MarketListing listing, {
    required bool insert,
  }) async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return false;
    final parsedPrice = ListingSearchUtils.parsePrice(listing.price);
    if (parsedPrice == null || parsedPrice <= 0) {
      _lastCloudSaveError = 'LISTING_INVALID_PRICE';
      return false;
    }
    final values = <String, dynamic>{
      'title': listing.title,
      'price': parsedPrice,
      'currency': listing.currency,
      'description': listing.description,
      'category': listing.category,
      'photo_urls': listing.photoUrls,
      'seller_phone': listing.sellerPhone,
    };
    _lastCloudSaveError = null;
    try {
      final List<dynamic> rows;
      if (insert) {
        rows = await client.from('listings').insert({
          'id': listing.id,
          ...values,
          'user_id': user.id,
        }).select('id');
      } else {
        rows = await client
            .from('listings')
            .update(values)
            .eq('id', listing.id)
            .eq('user_id', user.id)
            .select('id');
      }
      if (rows.isEmpty) {
        throw StateError('LISTING_NOT_SAVED: server returned no updated row');
      }
      return true;
    } catch (error) {
      _lastCloudSaveError = error.toString();
      return false;
    }
  }

  Future<bool> _isVipUser() async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return false;
    try {
      final profile = await client
          .from('profiles')
          .select('is_vip,vip_until')
          .eq('user_id', user.id)
          .maybeSingle();
      final vipUntilValue = profile?['vip_until'];
      final vipUntil = vipUntilValue is String ? DateTime.tryParse(vipUntilValue) : null;
      return profile?['is_vip'] == true &&
          (vipUntil == null || vipUntil.isAfter(DateTime.now().toUtc()));
    } catch (_) {
      return false;
    }
  }

  Future<List<String>> _uploadListingPhotos(
    List<XFile> photos,
    String listingId,
  ) async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null || photos.isEmpty) return const [];
    final urls = <String>[];
    final storage = client.storage.from('listing-photos');
    try {
      for (var i = 0; i < photos.length; i++) {
        final photo = photos[i];
        final extension = ListingPhotoUtils.extensionFor(photo.name, photo.mimeType);
        final path = '${user.id}/$listingId/${DateTime.now().microsecondsSinceEpoch}_$i.$extension';
        final bytes = await photo.readAsBytes();
        if (bytes.isEmpty) {
          throw StateError('LISTING_PHOTO_EMPTY: selected photo has no data');
        }
        await storage.uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: ListingPhotoUtils.contentTypeFor(photo.name, photo.mimeType),
            upsert: false,
          ),
        );
        urls.add(storage.getPublicUrl(path));
      }
      return urls;
    } catch (_) {
      await _removeUploadedListingPhotos(urls);
      rethrow;
    }
  }

  Future<void> _removeUploadedListingPhotos(List<String> urls) async {
    final client = _supabaseClient;
    if (client == null || urls.isEmpty) return;
    final paths = ListingPhotoUtils.storagePathsFromPublicUrls(urls);
    if (paths.isEmpty) return;
    try {
      await client.storage.from('listing-photos').remove(paths);
    } catch (_) {
      // Keep the original upload/publication error; cleanup is best-effort.
    }
  }

  Future<bool> _deleteListingFromCloud(String id) async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return false;
    try {
      final rows = await client
          .from('listings')
          .delete()
          .eq('id', id)
          .eq('user_id', user.id)
          .select('id');
      return rows.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _saveFavorites({String? accountKey}) async {
    final targetAccountKey = accountKey ?? _accountKey;
    final snapshot = _favoriteIds.toList();
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(
        'market_favorites_v1_$targetAccountKey',
        snapshot,
      );
    } catch (_) {
      // Favorites remain available for the current session if storage fails.
    }
  }


  Future<void> _showProfileDialog() async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return;
    final metadata = user.userMetadata ?? const <String, dynamic>{};
    final nameController = TextEditingController(
      text: metadata['full_name']?.toString() ?? metadata['name']?.toString() ?? '',
    );
    final phoneController = TextEditingController(
      text: KyrgyzPhoneFormatter.format(metadata['phone']?.toString() ?? user.phone ?? ''),
    );
    final lang = widget.locale.languageCode;
    final title = lang == 'ru' ? 'Мой профиль' : lang == 'uz' ? 'Mening profilim' : lang == 'tg' ? 'Профили ман' : 'Менин профилим';
    final nameLabel = lang == 'ru' ? 'Имя и фамилия' : lang == 'uz' ? 'Ism va familiya' : lang == 'tg' ? 'Ном ва насаб' : 'Аты-жөнү';
    final phoneLabel = lang == 'ru' ? 'Номер телефона' : lang == 'uz' ? 'Telefon raqami' : lang == 'tg' ? 'Рақами телефон' : 'Телефон номери';
    final emailLabel = lang == 'ru' ? 'Электронная почта' : lang == 'uz' ? 'Elektron pochta' : lang == 'tg' ? 'Почтаи электронӣ' : 'Электрондук почта';
    final saveLabel = lang == 'ru' ? 'Сохранить' : lang == 'uz' ? 'Saqlash' : lang == 'tg' ? 'Захира кардан' : 'Сактоо';
    final cancelLabel = lang == 'ru' ? 'Отмена' : lang == 'uz' ? 'Bekor qilish' : lang == 'tg' ? 'Бекор кардан' : 'Жокко чыгаруу';
    final success = lang == 'ru' ? 'Данные профиля сохранены.' : lang == 'uz' ? 'Profil ma’lumotlari saqlandi.' : lang == 'tg' ? 'Маълумоти профил захира шуд.' : 'Профил маалыматы сакталды.';
    final error = lang == 'ru' ? 'Не удалось сохранить профиль: ' : lang == 'uz' ? 'Profilni saqlab bo‘lmadi: ' : lang == 'tg' ? 'Профилро захира карда нашуд: ' : 'Профилди сактоо мүмкүн болгон жок: ';
    var busy = false;
    String? feedback;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 100,
                  decoration: InputDecoration(labelText: nameLabel),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  maxLength: 16,
                  inputFormatters: const [KyrgyzPhoneFormatter()],
                  decoration: InputDecoration(
                    labelText: phoneLabel,
                    counterText: '',
                    hintText: '+996 555 123 456',
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('$emailLabel: ${user.email ?? ''}'),
                ),
                if (feedback != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(feedback!, style: TextStyle(
                      color: feedback == success
                          ? Theme.of(dialogContext).colorScheme.primary
                          : Theme.of(dialogContext).colorScheme.error,
                    )),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(dialogContext),
              child: Text(cancelLabel),
            ),
            FilledButton(
              onPressed: busy ? null : () async {
                final fullName = nameController.text.trim();
                final phone = KyrgyzPhoneFormatter.format(phoneController.text);
                if (!ProfileCompletionUtils.isComplete(name: fullName, phone: phone)) {
                  setDialogState(() => feedback = lang == 'ru'
                      ? 'Заполните имя и номер телефона.'
                      : lang == 'uz' ? 'Ism va telefon raqamini kiriting.'
                      : lang == 'tg' ? 'Ном ва рақами телефонро пур кунед.'
                      : 'Аты-жөнүңүздү жана телефон номериңизди жазыңыз.');
                  return;
                }
                setDialogState(() { busy = true; feedback = null; });
                try {
                  await client.auth.updateUser(UserAttributes(data: {
                    'full_name': fullName,
                    'phone': phone,
                  }));
                  if (!dialogContext.mounted) return;
                  setDialogState(() { busy = false; feedback = success; });
                } catch (e) {
                  if (!dialogContext.mounted) return;
                  setDialogState(() { busy = false; feedback = error + e.toString(); });
                }
              },
              child: busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(saveLabel),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
    phoneController.dispose();
  }

  Future<void> _signOut() async {
    final lang = widget.locale.languageCode;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(lang == 'ru' ? 'Выйти из аккаунта?' : lang == 'uz' ? 'Hisobdan chiqilsinmi?' : lang == 'tg' ? 'Аз ҳисоб бароед?' : 'Аккаунттан чыгасызбы?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(_formText('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(lang == 'ru' ? 'Выйти' : lang == 'uz' ? 'Chiqish' : lang == 'tg' ? 'Баромадан' : 'Чыгуу')),
        ],
      ),
    );
    if (confirmed == true) await Supabase.instance.client.auth.signOut();
  }

  void _toggleFavorite(_MarketListing listing) {
    final wasFavorite = _favoriteIds.contains(listing.id);
    setState(() {
      if (wasFavorite) {
        _favoriteIds.remove(listing.id);
      } else {
        _favoriteIds.add(listing.id);
      }
    });
    _saveFavorites();
    final language = widget.locale.languageCode;
    final message = wasFavorite
        ? language == 'ru'
            ? 'Удалено из избранного'
            : language == 'uz'
                ? 'Saralanganlardan olib tashlandi'
                : language == 'tg'
                    ? 'Аз маҳбубҳо хориҷ шуд'
                    : 'Тандалгандардан алынды'
        : language == 'ru'
            ? 'Добавлено в избранное'
            : language == 'uz'
                ? 'Saralanganlarga qo‘shildi'
                : language == 'tg'
                    ? 'Ба маҳбубҳо илова шуд'
                    : 'Тандалгандарга кошулду';
    final undoLabel = language == 'ru'
        ? 'Отменить'
        : language == 'uz'
            ? 'Bekor qilish'
            : language == 'tg'
                ? 'Бекор кардан'
                : 'Артка кайтаруу';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: undoLabel,
            onPressed: () {
              if (!mounted) return;
              setState(() {
                if (wasFavorite) {
                  _favoriteIds.add(listing.id);
                } else {
                  _favoriteIds.remove(listing.id);
                }
              });
              _saveFavorites();
            },
          ),
        ),
      );
  }

  String? _selectedCategory;
  String _searchQuery = '';

  static const List<String> _categoryKeys = [
    'electronics', 'home', 'clothing', 'services', 'transport',
    'service_tamada', 'service_event_halls', 'service_photo_zone',
    'service_plumbing', 'service_construction', 'service_installation',
    'service_dismantling', 'service_electrical', 'service_cleaning',
    'service_catering', 'service_transport',
    'food', 'realEstate', 'construction', 'beauty', 'education',
    'agriculture', 'kids', 'sports', 'animals', 'furniture', 'other',
  ];

  static const List<IconData> _categoryIcons = [
    Icons.phone_android, Icons.chair_alt, Icons.checkroom, Icons.handyman,
    Icons.directions_car, Icons.mic, Icons.celebration, Icons.camera_alt,
    Icons.plumbing, Icons.home_repair_service, Icons.build,
    Icons.delete_sweep, Icons.electrical_services, Icons.cleaning_services,
    Icons.restaurant, Icons.local_shipping,
    Icons.restaurant, Icons.home_work, Icons.construction, Icons.content_cut,
    Icons.school, Icons.agriculture, Icons.child_care, Icons.sports_soccer,
    Icons.pets, Icons.weekend, Icons.grid_view,
  ];

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppActive = state == AppLifecycleState.resumed;
    if (_isAppActive) unawaited(_refreshAccountAccess());
    if (!_isAppActive) _isFeaturedUserScrolling = false;
    if (!_isAppActive && _featuredScrollController.hasClients) {
      _featuredScrollController.jumpTo(_featuredScrollController.offset);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    _featuredAutoScrollTimer?.cancel();
    _featuredScrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}.${local.month.toString().padLeft(2, '0')}.${local.year}';
  }

  String _formText(String key) {
    const values = {
      'ky': {
        'title': 'Аталышы',
        'home': 'Башкы бет',
        'more': 'Дагы',
        'price': 'Баасы',
        'currency': 'Валюта',
        'cabinet': 'Менин жарыяларым',
        'description': 'Сүрөттөмө',
        'chooseCategory': 'Категорияны тандаңыз',
        'cancel': 'Жокко чыгаруу',
        'save': 'Сактоо',
        'required': 'Бул талааны толтуруңуз',
        'details': 'Жарыянын маалыматы',
        'noResults': 'Издөө боюнча жарыя табылган жок.',
        'all': 'Баары',
      'update': 'Жаңыртуу',
      'invalidPrice': 'Бааны туура сан менен жазыңыз',
      'priceHint': 'Мисалы: 1250 же 1 250,50',
      'edit': 'Өзгөртүү',
      'delete': 'Өчүрүү',
      'confirmDelete': 'Бул жарыяны өчүрөсүзбү?',
      'deleted': 'Жарыя өчүрүлдү',
      'favorites': 'Тандалгандар',
      'noFavorites': 'Тандалган жарыялар азырынча жок.',
        'vipSellerBadge': 'VIP сатуучу',
        'vipListingBadge': 'VIP жарыя',
        'noFavoriteMatches': 'Тандалган жарыялар учурдагы издөө же чыпкаларга туура келбейт.',
      'sellerPhone': 'Сатуучунун телефону', 'invalidPhone': 'Телефон номерин туура жазыңыз', 'sellerContact': 'Сатуучу менен байланышуу', 'noSellerPhone': 'Сатуучу телефон номерин көрсөткөн эмес.', 'copyPhone': 'Номерди көчүрүү', 'phoneCopied': 'Телефон номери көчүрүлдү', 'callSeller': 'Чалуу', 'publishedAt': 'Жарыяланган күнү', 'tapPhoto': 'Сүрөттү чоңойтуу үчүн басыңыз', 'photoPrevious': 'Мурунку сүрөт', 'photoNext': 'Кийинки сүрөт', 'photoClose': 'Жабуу', 'photoUnavailable': 'Сүрөттү жүктөө мүмкүн болгон жок', 'photoPosition': 'Сүрөт', 'noDescription': 'Сүрөттөмө берилген эмес.', 'contactOpenError': 'Байланыш колдонмосун ачуу мүмкүн болгон жок.', 'registeredPhoneOnly': 'Бул талаада каттоодо көрсөткөн өз номериңиз колдонулат.', 'phoneWillSync': 'Бул жарыядагы эски номер профилиңиздеги номерден айырмаланат. Сактаганда профилдеги номер колдонулат.', 'profilePhoneMissing': 'Адегенде профилде Кыргызстан номерин сактаңыз.', 'legalTerms': 'Мен жарыялоо эрежелерине макулмун.', 'legalTermsDetail': 'Мыйзамсыз товарларды сатпайм. Мыйзам бузулган учурда Кыргыз Республикасынын мыйзамдары боюнча жеке жоопкерчилик тартам.', 'acceptTermsRequired': 'Жарыяны жарыялоо үчүн шарттарга макул болуңуз.', 'featuredListings': 'Актуалдуу жарыялар', 'noFeaturedListings': 'Азырынча актуалдуу жарыялар жок.', 'categoriesExpand': 'Дагы категориялар', 'categoriesCollapse': 'Жыйноо', 'messagesInbox': 'Билдирүүлөр', 'messageSeller': 'Жеке билдирүү', 'sellerRating': 'Сатуучунун рейтинги', 'responseTime': 'Орточо жооп берүү убактысы', 'sendMessage': 'Жөнөтүү', 'messageHint': 'Билдирүү жазыңыз', 'chatEmpty': 'Азырынча билдирүү жок.', 'rateSeller': 'Жооп берүү ылдамдыгын баалаңыз', 'ratingSaved': 'Баалооңуз сакталды.', 'signInToMessage': 'Сатуучуга жазуу үчүн аккаунтка кириңиз.', 'cannotMessageSelf': 'Өз жарыяңызга билдирүү жаза албайсыз.', 'responseUnknown': 'Жооп берүү убактысы азырынча белгисиз.', 'listingSubjectChanged': 'Жарыянын темасын өзгөртүүгө болбойт. Башка товарды сатуу үчүн жаңы жарыя түзүңүз.'
      },
      'ru': {
        'title': 'Название',
        'home': 'Главная',
        'more': 'Ещё',
        'price': 'Цена',
        'currency': 'Валюта',
        'cabinet': 'Мои объявления',
        'description': 'Описание',
        'chooseCategory': 'Выберите категорию',
        'cancel': 'Отмена',
        'save': 'Сохранить',
        'required': 'Заполните это поле',
        'details': 'Информация об объявлении',
        'noResults': 'По вашему запросу ничего не найдено.',
        'all': 'Все',
      'update': 'Обновить',
      'invalidPrice': 'Введите корректную цену больше нуля',
      'priceHint': 'Например: 1250 или 1 250,50',
      'edit': 'Изменить',
      'delete': 'Удалить',
      'confirmDelete': 'Удалить это объявление?',
      'deleted': 'Объявление удалено',
      'favorites': 'Избранное',
      'noFavorites': 'В избранном пока нет объявлений.',
        'vipSellerBadge': 'VIP-продавец',
        'vipListingBadge': 'VIP-объявление',
        'noFavoriteMatches': 'Избранные объявления не подходят под текущий поиск или фильтры.',
      'sellerPhone': 'Телефон продавца', 'invalidPhone': 'Введите корректный номер телефона', 'sellerContact': 'Связаться с продавцом', 'noSellerPhone': 'Продавец не указал номер телефона.', 'copyPhone': 'Копировать номер', 'phoneCopied': 'Номер телефона скопирован', 'callSeller': 'Позвонить', 'publishedAt': 'Дата публикации', 'tapPhoto': 'Нажмите на фото, чтобы увеличить', 'photoPrevious': 'Предыдущее фото', 'photoNext': 'Следующее фото', 'photoClose': 'Закрыть', 'photoUnavailable': 'Не удалось загрузить фотографию', 'photoPosition': 'Фото', 'noDescription': 'Описание не указано.', 'contactOpenError': 'Не удалось открыть приложение для связи.', 'registeredPhoneOnly': 'Здесь используется только номер, указанный при регистрации.', 'phoneWillSync': 'Номер в объявлении отличается от номера в профиле. При сохранении будет использован номер из профиля.', 'profilePhoneMissing': 'Сначала сохраните номер Кыргызстана в профиле.', 'legalTerms': 'Я согласен с условиями публикации.', 'legalTermsDetail': 'Я не буду продавать запрещённые товары. За нарушение закона несу личную ответственность по законодательству Кыргызской Республики.', 'acceptTermsRequired': 'Для публикации необходимо согласиться с условиями.', 'featuredListings': 'Актуальные объявления', 'noFeaturedListings': 'Пока нет актуальных объявлений.', 'categoriesExpand': 'Все категории', 'categoriesCollapse': 'Свернуть', 'messagesInbox': 'Сообщения', 'messageSeller': 'Написать в личку', 'sellerRating': 'Рейтинг продавца', 'responseTime': 'Среднее время ответа', 'sendMessage': 'Отправить', 'messageHint': 'Напишите сообщение', 'chatEmpty': 'Сообщений пока нет.', 'rateSeller': 'Оцените скорость ответа', 'ratingSaved': 'Ваша оценка сохранена.', 'signInToMessage': 'Войдите в аккаунт, чтобы написать продавцу.', 'cannotMessageSelf': 'Нельзя написать самому себе.', 'responseUnknown': 'Время ответа пока неизвестно.', 'listingSubjectChanged': 'Нельзя менять предмет продажи в уже опубликованном объявлении. Для другого товара или недвижимости создайте новое объявление.'
      },
      'uz': {
        'title': 'Nomi',
        'home': 'Bosh sahifa',
        'more': 'Yana',
        'price': 'Narx',
        'currency': 'Valyuta',
        'cabinet': 'Mening e’lonlarim',
        'description': 'Tavsif',
        'chooseCategory': 'Kategoriyani tanlang',
        'cancel': 'Bekor qilish',
        'save': 'Saqlash',
        'required': 'Bu maydonni to‘ldiring',
        'details': 'E’lon ma’lumotlari',
        'noResults': 'Qidiruv bo‘yicha e’lon topilmadi.',
        'all': 'Barchasi',
      'update': 'Yangilash',
      'invalidPrice': 'Noldan katta to‘g‘ri narx kiriting',
      'priceHint': 'Masalan: 1250 yoki 1 250,50',
      'edit': 'Tahrirlash',
      'delete': 'O‘chirish',
      'confirmDelete': 'Bu e’lon o‘chirilsinmi?',
      'deleted': 'E’lon o‘chirildi',
      'favorites': 'Saralanganlar',
      'noFavorites': 'Hozircha saralangan e’lonlar yo‘q.',
        'vipSellerBadge': 'VIP sotuvchi',
        'vipListingBadge': 'VIP e’lon',
        'noFavoriteMatches': 'Saralangan e’lonlar joriy qidiruv yoki filtrlarga mos kelmadi.',
      'sellerPhone': 'Sotuvchining telefoni', 'invalidPhone': 'Telefon raqamini to‘g‘ri kiriting', 'sellerContact': 'Sotuvchi bilan bog‘lanish', 'noSellerPhone': 'Sotuvchi telefon raqamini ko‘rsatmagan.', 'copyPhone': 'Raqamni nusxalash', 'phoneCopied': 'Telefon raqami nusxalandi', 'callSeller': 'Qo‘ng‘iroq qilish', 'publishedAt': 'E’lon sanasi', 'tapPhoto': 'Kattalashtirish uchun rasmni bosing', 'photoPrevious': 'Oldingi rasm', 'photoNext': 'Keyingi rasm', 'photoClose': 'Yopish', 'photoUnavailable': 'Rasmni yuklab bo‘lmadi', 'photoPosition': 'Rasm', 'noDescription': 'Tavsif kiritilmagan.', 'contactOpenError': 'Aloqa ilovasini ochib bo‘lmadi.', 'registeredPhoneOnly': 'Bu yerda faqat ro‘yxatdan o‘tishda ko‘rsatilgan raqamingiz ishlatiladi.', 'phoneWillSync': 'E’londagi eski raqam profilingizdagi raqamdan farq qiladi. Saqlashda profildagi raqam ishlatiladi.', 'profilePhoneMissing': 'Avval profilda Qirg‘iziston raqamini saqlang.', 'legalTerms': 'E’lon joylash shartlariga roziman.', 'legalTermsDetail': 'Taqiqlangan mahsulotlarni sotmayman. Qonun buzilgan taqdirda Qirg‘iz Respublikasi qonunlariga muvofiq shaxsan javob beraman.', 'acceptTermsRequired': 'E’lon joylash uchun shartlarga rozilik bering.', 'featuredListings': 'Dolzarb e’lonlar', 'noFeaturedListings': 'Hozircha dolzarb e’lonlar yo‘q.', 'categoriesExpand': 'Barcha kategoriyalar', 'categoriesCollapse': 'Yig‘ish', 'messagesInbox': 'Xabarlar', 'messageSeller': 'Shaxsiy xabar', 'sellerRating': 'Sotuvchi reytingi', 'responseTime': 'O‘rtacha javob vaqti', 'sendMessage': 'Yuborish', 'messageHint': 'Xabar yozing', 'chatEmpty': 'Hozircha xabar yo‘q.', 'rateSeller': 'Javob tezligini baholang', 'ratingSaved': 'Bahoyingiz saqlandi.', 'signInToMessage': 'Sotuvchiga yozish uchun hisobga kiring.', 'cannotMessageSelf': 'O‘zingizga xabar yubora olmaysiz.', 'responseUnknown': 'Javob vaqti hozircha noma’lum.', 'listingSubjectChanged': 'Joylangan e’londagi sotilayotgan mahsulotni o‘zgartirib bo‘lmaydi. Boshqa mahsulot yoki uy-joy uchun yangi e’lon yarating.'
      },
      'tg': {
        'title': 'Ном',
        'home': 'Асосӣ',
        'more': 'Бештар',
        'price': 'Нарх',
        'currency': 'Асъор',
        'cabinet': 'Эълонҳои ман',
        'description': 'Тавсиф',
        'chooseCategory': 'Категорияро интихоб кунед',
        'cancel': 'Бекор кардан',
        'save': 'Захира кардан',
        'required': 'Ин майдонро пур кунед',
        'details': 'Маълумоти эълон',
        'noResults': 'Аз рӯи ҷустуҷӯ эълон ёфт нашуд.',
        'all': 'Ҳама',
      'update': 'Навсозӣ',
      'invalidPrice': 'Нархи дурусти аз сифр зиёдро ворид кунед',
      'priceHint': 'Масалан: 1250 ё 1 250,50',
      'edit': 'Таҳрир',
      'delete': 'Нест кардан',
      'confirmDelete': 'Ин эълонро нест мекунед?',
      'deleted': 'Эълон нест карда шуд',
      'favorites': 'Маҳбубҳо',
      'noFavorites': 'Ҳоло эълони маҳбуб нест.',
        'vipSellerBadge': 'Фурӯшандаи VIP',
        'vipListingBadge': 'Эълони VIP',
        'noFavoriteMatches': 'Эълонҳои маҳбуб ба ҷустуҷӯ ё филтрҳои ҷорӣ мувофиқат намекунанд.',
      'sellerPhone': 'Телефони фурӯшанда', 'invalidPhone': 'Рақами телефонро дуруст ворид кунед', 'sellerContact': 'Тамос бо фурӯшанда', 'noSellerPhone': 'Фурӯшанда рақами телефонро нишон надодааст.', 'copyPhone': 'Нусхабардории рақам', 'phoneCopied': 'Рақами телефон нусхабардорӣ шуд', 'callSeller': 'Занг задан', 'publishedAt': 'Санаи нашр', 'tapPhoto': 'Барои калон кардан ба сурат пахш кунед', 'photoPrevious': 'Сурати қаблӣ', 'photoNext': 'Сурати навбатӣ', 'photoClose': 'Пӯшидан', 'photoUnavailable': 'Суратро бор кардан нашуд', 'photoPosition': 'Сурат', 'noDescription': 'Тавсиф нишон дода нашудааст.', 'contactOpenError': 'Кушодани барномаи тамос имкон нашуд.', 'registeredPhoneOnly': 'Дар ин майдон танҳо рақами ҳангоми бақайдгирӣ воридшуда истифода мешавад.', 'phoneWillSync': 'Рақами кӯҳнаи эълон аз рақами профил фарқ мекунад. Ҳангоми захира рақами профил истифода мешавад.', 'profilePhoneMissing': 'Аввал рақами Қирғизистонро дар профил захира кунед.', 'legalTerms': 'Ман ба шартҳои нашр розӣ ҳастам.', 'legalTermsDetail': 'Моли ғайриқонунӣ намефурӯшам. Дар сурати вайрон кардани қонун тибқи қонунгузории Ҷумҳурии Қирғизистон шахсан ҷавобгар мешавам.', 'acceptTermsRequired': 'Барои нашр ба шартҳо розӣ шавед.', 'featuredListings': 'Эълонҳои муҳим', 'noFeaturedListings': 'Ҳоло эълони муҳим нест.', 'categoriesExpand': 'Ҳамаи категорияҳо', 'categoriesCollapse': 'Пинҳон кардан', 'messagesInbox': 'Паёмҳо', 'messageSeller': 'Паёми шахсӣ', 'sellerRating': 'Рейтинги фурӯшанда', 'responseTime': 'Вақти миёнаи ҷавоб', 'sendMessage': 'Фиристодан', 'messageHint': 'Паём нависед', 'chatEmpty': 'Ҳоло паём нест.', 'rateSeller': 'Суръати ҷавобро баҳогузорӣ кунед', 'ratingSaved': 'Баҳои шумо захира шуд.', 'signInToMessage': 'Барои навиштан ба фурӯшанда ворид шавед.', 'cannotMessageSelf': 'Ба худ паём фиристода наметавонед.', 'responseUnknown': 'Вақти ҷавоб ҳоло маълум нест.', 'listingSubjectChanged': 'Мавзӯи фурӯшро дар эълони нашршуда иваз кардан мумкин нест. Барои моли дигар ё амволи ғайриманқул эълони нав созед.'
      },
    };
    return values[widget.locale.languageCode]?[key] ??
        values['ky']![key]!;
  }

  String get _publishingRules {
    final price = _vipPrice.toString();
    switch (widget.locale.languageCode) {
      case 'ru':
        return 'ПРАВИЛА ПУБЛИКАЦИИ\n'
            '• Бесплатно: одно объявление на пользователя. Оно действует 20 дней; для повторной публикации создайте новое объявление.\n'
            '• VIP-подписка: $price сом, срок действия — 1 год с даты активации. Количество VIP-объявлений не ограничено.';
      case 'uz':
        return 'E’LON JOYLASH QOIDALARI\n'
            '• Bepul: har bir foydalanuvchiga bitta e’lon. U 20 kun amal qiladi; qayta joylash uchun yangi e’lon yarating.\n'
            '• VIP obuna: $price som, faollashtirilgan kundan boshlab 1 yil. VIP e’lonlari soni cheklanmagan.';
      case 'tg':
        return 'ҚОИДАҲОИ ҶОЙГИРКУНИИ ЭЪЛОН\n'
            '• Ройгон: барои ҳар корбар як эълон. Он 20 рӯз амал мекунад; барои нашри нав эълони нав созед.\n'
            '• Обунаи VIP: $price сом, муҳлаташ 1 сол аз рӯзи фаъолсозӣ. Шумораи эълонҳои VIP маҳдуд нест.';
      default:
        return 'ЖАРЫЯ ЖАРЫЯЛОО ЭРЕЖЕЛЕРИ\n'
            '• Акысыз: ар бир колдонуучуга бир жарыя. Ал 20 күн иштейт; кайра жарыялоо үчүн жаңы жарыя түзүңүз.\n'
            '• VIP жазылуусу: $price сом, активдешкен күндөн тартып 1 жыл. VIP жарыяларынын саны чектелбейт.';
    }
  }

  void _resetListingFilters() {
    FocusScope.of(context).unfocus();
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _selectedCategory = null;
      _favoritesOnly = false;
    });
  }

  int _listingCountForCategory(String category) {
    if (category == 'services') {
      return _listings.where((listing) =>
          listing.category == 'services' || listing.category.startsWith('service_')).length;
    }
    return _listings.where((listing) => listing.category == category).length;
  }

  bool _listingMatchesCategory(_MarketListing listing, String category) {
    if (category == 'services') {
      return listing.category == 'services' || listing.category.startsWith('service_');
    }
    return listing.category == category;
  }

  List<_MarketListing> get _visibleListings {
    final query = ListingSearchUtils.normalizeText(_searchQuery);
    final normalizedPhoneQuery = ListingSearchUtils.normalizePhone(_searchQuery);
    final localizedCategory = AppLocalizations(widget.locale);
    final filtered = _listings.where((listing) {
      if (_selectedCategory != null && !_listingMatchesCategory(listing, _selectedCategory!)) {
        return false;
      }
      if (_favoritesOnly && !_favoriteIds.contains(listing.id)) return false;
      if (query.isEmpty) return true;

      final matchesText = ListingSearchUtils.matchesQuery(query, [
        listing.title,
        listing.description,
        listing.price,
        listing.currency,
        listing.sellerPhone,
        listing.category,
        localizedCategory.text(listing.category),
      ]);
      final normalizedPhone = ListingSearchUtils.normalizePhone(listing.sellerPhone);
      final matchesPhone = normalizedPhoneQuery.length >= 3 &&
          normalizedPhone.contains(normalizedPhoneQuery);
      return matchesText || matchesPhone;
    }).toList();

    filtered.sort((a, b) {
      if (query.isNotEmpty) {
        final aScore = ListingSearchUtils.relevanceScore(
          query,
          title: a.title,
          description: a.description,
          category: localizedCategory.text(a.category),
          phone: a.sellerPhone,
        );
        final bScore = ListingSearchUtils.relevanceScore(
          query,
          title: b.title,
          description: b.description,
          category: localizedCategory.text(b.category),
          phone: b.sellerPhone,
        );
        final relevanceComparison = bScore.compareTo(aScore);
        if (relevanceComparison != 0) return relevanceComparison;
      }
      return _compareListingsBySelectedSort(a, b);
    });
    return filtered;
  }

  int _compareListingsBySelectedSort(_MarketListing a, _MarketListing b) {
    if (_listingSortMode == 'newest') return _compareListingDates(a, b);

    // Prices in KGS and USD are grouped separately; they are never compared
    // as if the two currencies had the same value.
    final currencyComparison = ListingSearchUtils.currencyGroup(a.currency)
        .compareTo(ListingSearchUtils.currencyGroup(b.currency));
    if (currencyComparison != 0) return currencyComparison;

    final aPrice = ListingSearchUtils.parsePrice(a.price);
    final bPrice = ListingSearchUtils.parsePrice(b.price);
    if (aPrice == null && bPrice != null) return 1;
    if (aPrice != null && bPrice == null) return -1;
    if (aPrice != null && bPrice != null) {
      final comparison = aPrice.compareTo(bPrice);
      if (comparison != 0) {
        return _listingSortMode == 'priceHigh' ? -comparison : comparison;
      }
    }
    return _compareListingDates(a, b);
  }

  int _compareListingDates(_MarketListing a, _MarketListing b) {
    final aDate = a.createdAt;
    final bDate = b.createdAt;
    if (aDate == null && bDate == null) return a.id.compareTo(b.id);
    if (aDate == null) return 1;
    if (bDate == null) return -1;
    final comparison = bDate.compareTo(aDate);
    return comparison != 0 ? comparison : a.id.compareTo(b.id);
  }

  String? _listingSubjectType(String title, String description, String category) {
    const subjectWords = <String, List<String>>{
      'vehicle': [
        'автомобил', 'машин', 'унаа', 'жүк ташуучу', 'мотоцикл', 'авто',
        'транспорт', 'avtomobil', 'mashina', 'mototsikl', 'мошин', 'нақлиёт',
      ],
      'property': [
        'үй сат', 'үй сатыл', 'үй', 'батир', 'квартира', 'участок',
        'жер тилке', 'дом', 'недвижим', 'коттедж', 'uy', 'kvartira',
        'hovli', 'yer uchastka', 'хона', 'замин', 'ҳавли',
      ],
      'electronics': [
        'телефон', 'смартфон', 'ноутбук', 'компьютер', 'планшет',
        'телевизор', 'наушник', 'камера', 'холодильник', 'стиральн',
        'telefon', 'noutbuk', 'kompyuter', 'televizor', 'компютер',
      ],
      'furniture': [
        'диван', 'стол', 'стул', 'шкаф', 'кровать', 'эмерек',
        'керебет', 'мебель', 'mebel', 'мебел',
      ],
      'animals': [
        'кой', 'эчки', 'жылкы', 'мал', 'ит', 'мышык', 'корова',
        'лошад', 'овца', 'коза', 'баран', 'щенок', 'котён', 'sigir',
        'ot', 'qo‘y', 'echki', 'chorva', 'гӯсфанд', 'буз',
      ],
      'clothing': [
        'кийим', 'көйнөк', 'бут кийим', 'куртка', 'шым', 'пальто',
        'одежд', 'плать', 'обув', 'брюк', 'kiyim', 'ko‘ylak',
        'oyoq kiyim', 'либос', 'пойафзол', 'курта',
      ],
      'food': [
        'тамак', 'азыкт', 'сүт', 'эт', 'нан', 'жемиш', 'жашылча',
        'продукт', 'молоко', 'мясо', 'хлеб', 'фрукт', 'овощ',
        'oziq-ovqat', 'sut', 'go‘sht', 'non', 'маҳсулот', 'шир', 'гӯшт',
      ],
    };
    const categoryTypes = <String, String>{
      'transport': 'vehicle',
      'realEstate': 'property',
      'electronics': 'electronics',
      'home': 'furniture',
      'furniture': 'furniture',
      'animals': 'animals',
      'clothing': 'clothing',
      'food': 'food',
    };

    // The title is the strongest signal. Description text can mention
    // unrelated items (for example, "exchange for a car").
    final normalizedTitle = title.toLowerCase();
    for (final entry in subjectWords.entries) {
      if (entry.value.any(normalizedTitle.contains)) return entry.key;
    }
    final categorySubject = categoryTypes[category];
    if (categorySubject != null) return categorySubject;

    final normalizedDescription = description.toLowerCase();
    for (final entry in subjectWords.entries) {
      if (entry.value.any(normalizedDescription.contains)) return entry.key;
    }
    return null;
  }

  bool _isDifferentListingSubject(_MarketListing original, String newTitle,
      String newDescription, String newCategory) {
    // A published listing's category is immutable too. The server trigger
    // enforces this rule; mirror it here so users see a clear warning before
    // an update request is sent.
    if (newCategory != original.category) return true;

    final oldSubject = _listingSubjectType(
      original.title, original.description, original.category,
    );
    final newSubject = _listingSubjectType(
      newTitle, newDescription, newCategory,
    );
    return oldSubject != null && newSubject != null && oldSubject != newSubject;
  }

  Future<void> _showAddListingDialog({_MarketListing? existing}) async {
    final isVip = await _isVipUser();
    if (!mounted) return;
    final photoLimit = isVip ? 5 : 1;
    final titleController = TextEditingController(text: existing?.title ?? '');
    final priceController = TextEditingController(text: existing?.price ?? '');
    final descriptionController = TextEditingController(text: existing?.description ?? '');
    final user = _supabaseClient?.auth.currentUser;
    final registeredPhone = KyrgyzPhoneFormatter.format(user?.userMetadata?['phone']?.toString() ?? user?.phone ?? '');
    final sellerPhoneController = TextEditingController(text: user == null ? (existing?.sellerPhone ?? '') : registeredPhone);
    var acceptedLegalTerms = existing != null;
    String category = existing?.category ?? _selectedCategory ?? _categoryKeys.first;
    String currency = existing?.currency ?? 'KGS';
    final selectedPhotos = <XFile>[];
    final retainedPhotoUrls = [...?existing?.photoUrls];
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<_MarketListing>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          insetPadding: EdgeInsets.zero,
          constraints: BoxConstraints.tight(MediaQuery.sizeOf(context)),
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          title: Text(existing == null
              ? widget.locale.languageCode == 'ru'
                  ? 'Новое объявление'
                  : widget.locale.languageCode == 'uz'
                      ? 'Yangi e’lon'
                      : widget.locale.languageCode == 'tg'
                          ? 'Эълони нав'
                          : 'Жаңы жарыя'
              : _formText('edit')),
          content: SizedBox(
            width: double.infinity,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Card(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_publishingRules),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        widget.locale.languageCode == 'ru'
                            ? 'ФОТОГРАФИИ: бесплатно — 1, VIP — 5 (максимум)'
                            : widget.locale.languageCode == 'uz'
                                ? 'RASMLAR: bepul — 1 ta, VIP — 5 ta (eng ko‘pi)'
                                : widget.locale.languageCode == 'tg'
                                    ? 'СУРАТҲО: ройгон — 1, VIP — 5 (ҳадди аксар)'
                                    : 'СҮРӨТТӨР: акысыз — 1, VIP — 5 (эң көп)',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        widget.locale.languageCode == 'ru'
                            ? 'Выбрано: ${retainedPhotoUrls.length + selectedPhotos.length}/$photoLimit'
                            : widget.locale.languageCode == 'uz'
                                ? 'Tanlandi: ${retainedPhotoUrls.length + selectedPhotos.length}/$photoLimit'
                                : widget.locale.languageCode == 'tg'
                                    ? 'Интихоб шуд: ${retainedPhotoUrls.length + selectedPhotos.length}/$photoLimit'
                                    : 'Тандалды: ${retainedPhotoUrls.length + selectedPhotos.length}/$photoLimit',
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ...retainedPhotoUrls.map((url) => Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                url,
                                width: 76,
                                height: 76,
                                cacheWidth: 228,
                                cacheHeight: 228,
                                fit: BoxFit.contain,
                                loadingBuilder: (context, child, progress) =>
                                    progress == null
                                        ? child
                                        : Container(
                                            width: 76,
                                            height: 76,
                                            color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                            child: const Center(
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            ),
                                          ),
                                errorBuilder: (_, __, ___) => Container(
                                  width: 76,
                                  height: 76,
                                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                  child: const Icon(Icons.broken_image_outlined),
                                ),
                              ),
                            ),
                            Positioned(
                              right: 0,
                              top: 0,
                              child: IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () => setDialogState(() => retainedPhotoUrls.remove(url)),
                                icon: const Icon(Icons.cancel, color: Colors.red),
                              ),
                            ),
                          ],
                        )),
                        ...selectedPhotos.map((photo) => Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(File(photo.path), width: 76, height: 76, fit: BoxFit.contain),
                            ),
                            Positioned(
                              right: 0,
                              top: 0,
                              child: IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () => setDialogState(() => selectedPhotos.remove(photo)),
                                icon: const Icon(Icons.cancel, color: Colors.red),
                              ),
                            ),
                          ],
                        )),
                      ],
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: retainedPhotoUrls.length + selectedPhotos.length >= photoLimit
                          ? null
                          : () async {
                              final remaining = photoLimit - retainedPhotoUrls.length - selectedPhotos.length;
                              final picked = await ImagePicker().pickMultiImage(
                                limit: remaining,
                                // Keep the source orientation and aspect ratio; these are
                                // maximum bounds, not a forced square crop.
                                imageQuality: 80,
                                maxWidth: 1280,
                                maxHeight: 1280,
                              );
                              if (picked.isNotEmpty) {
                                setDialogState(() {
                                  selectedPhotos.addAll(picked.take(remaining));
                                });
                              }
                            },
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(widget.locale.languageCode == 'ru'
                          ? 'Добавить фото'
                          : widget.locale.languageCode == 'uz'
                              ? 'Rasm qo‘shish'
                              : widget.locale.languageCode == 'tg'
                                  ? 'Иловаи сурат'
                                  : 'Сүрөт кошуу'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: titleController,
                      maxLength: 100,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(labelText: _formText('title')),
                      validator: (value) => value == null || value.trim().isEmpty
                          ? _formText('required')
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: priceController,
                      maxLength: 15,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9., ]')),
                      ],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: _formText('price'),
                        hintText: _formText('priceHint'),
                      ),
                      validator: (value) {
                        final parsed = ListingSearchUtils.parsePrice(value ?? '');
                        return parsed == null || parsed <= 0
                            ? _formText('invalidPrice')
                            : null;
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: currency,
                      decoration: InputDecoration(labelText: _formText('currency')),
                      items: const [
                        DropdownMenuItem(value: 'KGS', child: Text('KGS — Кыргыз сом')),
                        DropdownMenuItem(value: 'USD', child: Text('USD — US dollar')),
                      ],
                      onChanged: (value) { if (value != null) setDialogState(() => currency = value); },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: category,
                      decoration: InputDecoration(
                        labelText: _formText('chooseCategory'),
                      ),
                      items: _categoryKeys
                          .map((key) => DropdownMenuItem(
                                value: key,
                                child: Text(
                                  AppLocalizations(widget.locale).text(key),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => category = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    if (existing != null &&
                        user != null &&
                        existing.sellerPhone.trim().isNotEmpty &&
                        KyrgyzPhoneFormatter.subscriberDigits(existing.sellerPhone) !=
                            KyrgyzPhoneFormatter.subscriberDigits(registeredPhone))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.info_outline, color: Theme.of(context).colorScheme.primary),
                            const SizedBox(width: 8),
                            Expanded(child: Text(_formText('phoneWillSync'))),
                          ],
                        ),
                      ),
                    TextFormField(
                      key: const ValueKey('registered_seller_phone'),
                      controller: sellerPhoneController,
                      readOnly: user != null,
                      keyboardType: TextInputType.phone,
                      inputFormatters: const [KyrgyzPhoneFormatter()],
                      decoration: InputDecoration(
                        labelText: _formText('sellerPhone'),
                        hintText: '+996 777 463 735',
                        helperText: user == null ? null : _formText('registeredPhoneOnly'),
                        prefixIcon: const Icon(Icons.phone_outlined),
                      ),
                      validator: (value) {
                        final digits = KyrgyzPhoneFormatter.subscriberDigits(value ?? '');
                        if (user != null && KyrgyzPhoneFormatter.subscriberDigits(registeredPhone).length != 9) {
                          return _formText('profilePhoneMissing');
                        }
                        if (user != null && digits != KyrgyzPhoneFormatter.subscriberDigits(registeredPhone)) {
                          return _formText('registeredPhoneOnly');
                        }
                        if (user == null && value != null && value.trim().isNotEmpty && digits.length != 9) {
                          return _formText('invalidPhone');
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    CheckboxListTile(
                      key: const ValueKey('accept_listing_terms'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: acceptedLegalTerms,
                      onChanged: (value) => setDialogState(() => acceptedLegalTerms = value ?? false),
                      title: Text(_formText('legalTerms')),
                      subtitle: Text(_formText('legalTermsDetail')),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: descriptionController,
                      maxLength: 2000,
                      maxLines: 4,
                      decoration: InputDecoration(
                        labelText: _formText('description'),
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_formText('cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (!acceptedLegalTerms) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_formText('acceptTermsRequired'))));
                  return;
                }
                if (formKey.currentState!.validate()) {
                  if (existing != null && _isDifferentListingSubject(
                    existing,
                    titleController.text.trim(),
                    descriptionController.text.trim(),
                    category,
                  )) {
                    showDialog<void>(
                      context: dialogContext,
                      builder: (warningContext) => AlertDialog(
                        icon: const Icon(Icons.warning_amber_rounded, color: Colors.orange),
                        title: Text(_formText('listingSubjectChanged')),
                        actions: [
                          FilledButton(
                            onPressed: () => Navigator.pop(warningContext),
                            child: Text(_formText('cancel')),
                          ),
                        ],
                      ),
                    );
                    return;
                  }
                  Navigator.pop(
                    dialogContext,
                    _MarketListing(
                      id: existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
                      title: titleController.text.trim(),
                      price: priceController.text.trim(),
                      description: descriptionController.text.trim(),
                      category: category,
                      currency: currency,
                      photoUrls: retainedPhotoUrls,
                      sellerPhone: sellerPhoneController.text.trim(),
                      sellerId: existing?.sellerId ?? _supabaseClient?.auth.currentUser?.id,
                      createdAt: existing?.createdAt ?? DateTime.now(),
                    ),
                  );
                }
              },
              child: Text(_formText(existing == null ? 'save' : 'update')),
            ),
          ],
        ),
      ),
    );

    // Keep dialog controllers alive until the closing route transition has finished.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    titleController.dispose();
    priceController.dispose();
    descriptionController.dispose();
    sellerPhoneController.dispose();

    if (!mounted || result == null) return;
    List<String> uploadedPhotoUrls = [];
    try {
      uploadedPhotoUrls = await _uploadListingPhotos(selectedPhotos, result.id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations(widget.locale).text('photoUploadFailed'))),
        );
      }
      return;
    }
    final listingWithPhotos = _MarketListing(
      id: result.id,
      title: result.title,
      price: result.price,
      description: result.description,
      category: result.category,
      currency: result.currency,
      photoUrls: [...result.photoUrls, ...uploadedPhotoUrls],
      sellerPhone: result.sellerPhone,
      sellerId: result.sellerId,
      createdAt: result.createdAt,
    );
    final hasCloudAccount = _supabaseClient?.auth.currentUser != null;
    final cloudSaved = await _saveListingToCloud(
      listingWithPhotos,
      insert: existing == null,
    );
    if (hasCloudAccount && !cloudSaved) {
      await _removeUploadedListingPhotos(uploadedPhotoUrls);
      if (!mounted) return;
      final language = widget.locale.languageCode;
      final error = _lastCloudSaveError ?? '';
      final message = error.contains('LISTING_CATEGORY_IMMUTABLE')
              ? language == 'ru'
                  ? 'Нельзя менять категорию опубликованного объявления. Для другого товара создайте новое объявление.'
                  : language == 'uz'
                      ? 'Joylangan e’lon kategoriyasini o‘zgartirib bo‘lmaydi. Boshqa mahsulot uchun yangi e’lon yarating.'
                      : language == 'tg'
                          ? 'Категорияи эълони нашршударо тағйир додан мумкин нест. Барои моли дигар эълони нав созед.'
                          : 'Жарыяланган жарыянын категориясын өзгөртүүгө болбойт. Башка товар үчүн жаңы жарыя түзүңүз.'
              : error.contains('FREE_LISTING_LIMIT')
              ? language == 'ru'
                  ? 'Бесплатное объявление уже использовано. Следующее можно разместить через 20 дней.'
                  : language == 'uz'
                      ? 'Bepul e’lon ishlatildi. Keyingisini 20 kundan keyin joylashtirasiz.'
                      : language == 'tg'
                          ? 'Эълони ройгон истифода шуд. Эълони навро пас аз 20 рӯз гузоред.'
                          : 'Акысыз жарыя колдонулду. Кийинкисин 20 күндөн кийин жарыялай аласыз.'
              : AppLocalizations(widget.locale).text('listingSaveFailed');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    if (cloudSaved && existing != null) {
      final removedPhotoUrls = existing.photoUrls
          .where((url) => !listingWithPhotos.photoUrls.contains(url))
          .toList();
      await _removeUploadedListingPhotos(removedPhotoUrls);
    }
    setState(() {
      if (existing == null) {
        _listings.add(listingWithPhotos);
      } else {
        final index = _listings.indexWhere((item) => item.id == existing.id);
        if (index != -1) _listings[index] = listingWithPhotos;
      }
      _selectedCategory = null;
      _searchController.clear();
      _searchQuery = '';
    });
    final saved = await _saveListings();
    await _refreshVipSellerIds();
    if (cloudSaved && existing == null) {
      await _refreshVipStatus();
    }
    if (!mounted) return;
    final language = widget.locale.languageCode;
    final message = cloudSaved
        ? language == 'ru'
            ? 'Объявление опубликовано и доступно всем пользователям.'
            : language == 'uz'
                ? 'E’lon joylandi va barcha foydalanuvchilarga ko‘rinadi.'
                : language == 'tg'
                    ? 'Эълон нашр шуд ва барои ҳамаи корбарон дастрас аст.'
                    : 'Жарыя жарыяланды жана бардык колдонуучуларга көрүнөт.'
        : saved
        ? existing != null
            ? language == 'ru'
                ? 'Изменения сохранены на этом устройстве.'
                : language == 'uz'
                    ? 'O‘zgarishlar ushbu qurilmada saqlandi.'
                    : language == 'tg'
                        ? 'Тағйирот дар ин дастгоҳ захира шуд.'
                        : 'Өзгөртүүлөр бул түзмөктө сакталды.'
            : language == 'ru'
                ? 'Объявление сохранено на этом устройстве.'
                : language == 'uz'
                    ? 'E’lon ushbu qurilmada saqlandi.'
                    : language == 'tg'
                        ? 'Эълон дар ин дастгоҳ захира шуд.'
                        : 'Жарыя бул түзмөктө сакталды.'
        : language == 'ru'
            ? 'Объявление добавлено, но сохранить его не удалось.'
            : language == 'uz'
                ? 'E’lon qo‘shildi, lekin saqlanmadi.'
                : language == 'tg'
                    ? 'Эълон илова шуд, аммо захира нашуд.'
                    : 'Жарыя кошулду, бирок сакталган жок.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _deleteListing(_MarketListing listing) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_formText('delete')),
        content: Text(_formText('confirmDelete')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_formText('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_formText('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final hasCloudAccount = _supabaseClient?.auth.currentUser != null;
    if (hasCloudAccount) {
      final deleted = await _deleteListingFromCloud(listing.id);
      if (!deleted) {
        if (!mounted) return;
        final lang = widget.locale.languageCode;
        final message = lang == 'ru'
            ? 'Не удалось удалить объявление на сервере. Проверьте интернет и попробуйте снова.'
            : lang == 'uz'
                ? 'E’lon serverdan o‘chirilmadi. Internetni tekshirib, qayta urinib ko‘ring.'
                : lang == 'tg'
                    ? 'Эълон аз сервер нест карда нашуд. Интернетро санҷида, дубора кӯшиш кунед.'
                    : 'Жарыя серверден өчүрүлгөн жок. Интернетти текшерип, кайра аракет кылыңыз.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
        return;
      }
    }
    if (hasCloudAccount) {
      await _removeUploadedListingPhotos(listing.photoUrls);
    }
    setState(() {
      _listings.removeWhere((item) => item.id == listing.id);
      _favoriteIds.remove(listing.id);
    });
    await _saveListings();
    await _saveFavorites();
    await _refreshVipSellerIds();
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_formText('deleted'))),
    );
  }

  Future<Map<String, dynamic>> _loadSellerPublicStats(String sellerId) async {
    final client = _supabaseClient;
    if (client == null) throw StateError('Supabase is not available');
    final results = await Future.wait([
      client.rpc('get_seller_response_stats', params: {'p_seller_id': sellerId}),
      client.rpc('get_seller_response_rating', params: {'p_seller_id': sellerId}),
    ]);
    final responseRows = results[0] as List;
    final ratingRows = results[1] as List;
    return {
      'average_response_minutes': responseRows.isEmpty ? 0 : responseRows.first['average_response_minutes'],
      'response_count': responseRows.isEmpty ? 0 : responseRows.first['response_count'],
      'average_rating': ratingRows.isEmpty ? 0 : ratingRows.first['average_rating'],
      'rating_count': ratingRows.isEmpty ? 0 : ratingRows.first['rating_count'],
    };
  }

  String _sellerStatsText(String key) {
    const values = {
      'ky': {'loading': 'Сатуучунун маалыматы жүктөлүүдө…', 'unavailable': 'Сатуучунун рейтинги азырынча жеткиликсиз.', 'noRatings': 'Азырынча баалоо жок.'},
      'ru': {'loading': 'Загружаем данные продавца…', 'unavailable': 'Рейтинг продавца сейчас недоступен.', 'noRatings': 'Пока нет оценок.'},
      'uz': {'loading': 'Sotuvchi ma’lumotlari yuklanmoqda…', 'unavailable': 'Sotuvchi reytingi hozircha mavjud emas.', 'noRatings': 'Hozircha baholar yo‘q.'},
      'tg': {'loading': 'Маълумоти фурӯшанда бор шуда истодааст…', 'unavailable': 'Рейтинги фурӯшанда ҳоло дастрас нест.', 'noRatings': 'Ҳоло баҳо нест.'},
    };
    return values[widget.locale.languageCode]?[key] ?? values['ky']![key]!;
  }

  String _responseTimeLabel(dynamic value) {
    final minutes = (value as num?)?.round() ?? 0;
    if (minutes <= 0) return _formText('responseUnknown');
    final language = widget.locale.languageCode;
    final minuteUnit = language == 'ru'
        ? 'мин.'
        : language == 'uz'
            ? 'daq.'
            : language == 'tg'
                ? 'дақ.'
                : 'мүн.';
    final hourUnit = language == 'ru'
        ? 'ч'
        : language == 'uz'
            ? 'soat'
            : language == 'tg'
                ? 'соат'
                : 'саат';
    final duration = minutes < 60
        ? '$minutes $minuteUnit'
        : '${minutes ~/ 60} $hourUnit ${minutes % 60} $minuteUnit';
    return '${_formText('responseTime')}: $duration';
  }

  String _formatMessageTime(dynamic rawDate) =>
      ChatMessageUtils.formatTimestamp(rawDate);

  Future<void> _showSellerInbox() async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return;
    try {
      final conversations = await client
          .from('marketplace_conversations')
          .select('id,listing_id,buyer_id,seller_id,created_at')
          .or('buyer_id.eq.${user.id},seller_id.eq.${user.id}')
          .order('created_at', ascending: false);
      if (conversations.isEmpty) {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(_formText('messagesInbox')),
            content: Text(_formText('chatEmpty')),
            actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(_formText('cancel')))],
          ),
        );
        return;
      }
      final conversationIds = conversations.map((row) => row['id'].toString()).toList();
      final listingIds = conversations.map((row) => row['listing_id'].toString()).toSet().toList();
      final listingRows = await client
          .from('listings')
          .select('id,title,price,currency,description,category,photo_urls,seller_phone,user_id,created_at')
          .inFilter('id', listingIds);
      final lastRows = await client
          .from('marketplace_messages')
          .select('conversation_id,body,sender_id,created_at')
          .inFilter('conversation_id', conversationIds)
          .order('created_at', ascending: false);
      final listingsById = {
        for (final row in listingRows) row['id'].toString(): Map<String, dynamic>.from(row),
      };
      final latestByConversation = <String, Map<String, dynamic>>{};
      for (final row in lastRows) {
        latestByConversation.putIfAbsent(
          row['conversation_id'].toString(),
          () => Map<String, dynamic>.from(row),
        );
      }
      final items = conversations
          .where((row) => listingsById.containsKey(row['listing_id'].toString()))
          .toList()
        ..sort((a, b) {
          final aLatest = latestByConversation[a['id'].toString()];
          final bLatest = latestByConversation[b['id'].toString()];
          final aDate = DateTime.tryParse(aLatest?['created_at']?.toString() ?? '') ??
              DateTime.tryParse(a['created_at'].toString()) ?? DateTime(2000);
          final bDate = DateTime.tryParse(bLatest?['created_at']?.toString() ?? '') ??
              DateTime.tryParse(b['created_at'].toString()) ?? DateTime(2000);
          return bDate.compareTo(aDate);
        });
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Scaffold(
          appBar: AppBar(title: Text(_formText('messagesInbox'))),
          body: SafeArea(
            child: SizedBox(
            width: double.infinity,
            height: double.infinity,
            child: items.isEmpty
                ? Center(child: Text(_formText('chatEmpty')))
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final conversation = items[index];
                      final listingData = listingsById[conversation['listing_id'].toString()]!;
                      final listing = _MarketListing.fromJson(listingData);
                      final latest = latestByConversation[conversation['id'].toString()];
                      final previewBody = latest?['body']?.toString() ?? _formText('chatEmpty');
                      final ownPrefix = widget.locale.languageCode == 'ru'
                          ? 'Вы: '
                          : widget.locale.languageCode == 'uz'
                              ? 'Siz: '
                              : widget.locale.languageCode == 'tg'
                                  ? 'Шумо: '
                                  : 'Сиз: ';
                      final preview = latest != null && latest['sender_id'] == user.id
                          ? '$ownPrefix$previewBody'
                          : previewBody;
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          _openSellerChat(listing, existingConversationId: conversation['id'].toString());
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              const CircleAvatar(
                                radius: 22,
                                child: Icon(Icons.chat_bubble_outline),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            listing.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        if (latest?['created_at'] != null) ...[
                                          const SizedBox(width: 8),
                                          Text(
                                            _formatMessageTime(latest!['created_at']),
                                            style: Theme.of(context).textTheme.labelSmall,
                                          ),
                                        ],
                                      ],
                                    ),
                                    if (_isVipSeller(listing)) ...[
                                      const SizedBox(height: 5),
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: _vipBadge('vipListingBadge'),
                                      ),
                                    ],
                                    const SizedBox(height: 5),
                                    Text(
                                      preview,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.bodyMedium,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.locale.languageCode == 'ru'
              ? 'Не удалось загрузить сообщения. Проверьте настройки чата в Supabase.'
              : widget.locale.languageCode == 'uz'
                  ? 'Xabarlarni yuklab bo‘lmadi. Supabase chat sozlamalarini tekshiring.'
                  : widget.locale.languageCode == 'tg'
                      ? 'Паёмҳоро бор кардан нашуд. Танзимоти чатро дар Supabase санҷед.'
                      : 'Билдирүүлөр жүктөлгөн жок. Supabase чат жөндөөлөрүн текшериңиз.')),
        );
      }
    }
  }

  Future<void> _openSellerChat(_MarketListing listing, {String? existingConversationId}) async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_formText('signInToMessage'))));
      return;
    }
    final sellerId = listing.sellerId;
    if (sellerId == null || (sellerId == user.id && existingConversationId == null)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_formText('cannotMessageSelf'))));
      return;
    }
    final isBuyer = sellerId != user.id;

    final messageController = TextEditingController();
    try {
      var conversationId = existingConversationId;
      if (conversationId == null) {
        var conversation = await client
            .from('marketplace_conversations')
            .select('id')
            .eq('listing_id', listing.id)
            .eq('buyer_id', user.id)
            .maybeSingle();
        if (conversation == null) {
          try {
            conversation = await client
                .from('marketplace_conversations')
                .insert({'listing_id': listing.id, 'buyer_id': user.id, 'seller_id': sellerId})
                .select('id')
                .single();
          } catch (_) {
            // Another device may have created the unique listing/buyer thread.
            conversation = await client
                .from('marketplace_conversations')
                .select('id')
                .eq('listing_id', listing.id)
                .eq('buyer_id', user.id)
                .maybeSingle();
            if (conversation == null) rethrow;
          }
        }
        conversationId = conversation['id'].toString();
      }
      var messages = (await client
          .from('marketplace_messages')
          .select('id,sender_id,body,created_at')
          .eq('conversation_id', conversationId)
          .order('created_at')).map((row) => Map<String, dynamic>.from(row)).toList();
      final prior = isBuyer
          ? await client
              .from('seller_response_ratings')
              .select('rating')
              .eq('conversation_id', conversationId)
              .eq('reviewer_id', user.id)
              .maybeSingle()
          : null;
      var rating = (prior?['rating'] as num?)?.toInt() ?? 0;
      var sending = false;
      var draftMessage = messageController.text.trim();
      var ratingSaving = false;
      var refreshingMessages = false;
      String? errorText;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> sendMessage() async {
              final body = messageController.text.trim();
              if (body.isEmpty || sending) return;
              setDialogState(() { sending = true; errorText = null; });
              try {
                final inserted = await client.from('marketplace_messages').insert({
                  'conversation_id': conversationId,
                  'sender_id': user.id,
                  'body': body,
                }).select('id,sender_id,body,created_at').single();
                if (!dialogContext.mounted) return;
                messageController.clear();
                setDialogState(() {
                  draftMessage = '';
                  messages = [...messages, Map<String, dynamic>.from(inserted)];
                });
              } catch (_) {
                if (dialogContext.mounted) {
                  final language = widget.locale.languageCode;
                  setDialogState(() => errorText = language == 'ru'
                      ? 'Не удалось отправить сообщение. Проверьте интернет и миграцию чата.'
                      : language == 'uz'
                          ? 'Xabar yuborilmadi. Internet va chat migratsiyasini tekshiring.'
                          : language == 'tg'
                              ? 'Паём фиристода нашуд. Интернет ва муҳоҷирати чатро санҷед.'
                              : 'Билдирүү жөнөтүлгөн жок. Интернетти жана чат миграциясын текшериңиз.');
                }
              } finally {
                if (dialogContext.mounted) setDialogState(() => sending = false);
              }
            }

            return Scaffold(
            appBar: AppBar(
            toolbarHeight: _isVipSeller(listing) ? 100 : 72,
            titleSpacing: 16,
            title: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _formText('messageSeller'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        listing.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(dialogContext).textTheme.bodySmall,
                      ),
                      if (_isVipSeller(listing)) ...[
                        const SizedBox(height: 5),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _vipBadge('vipListingBadge'),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: AppLocalizations(widget.locale).text('refreshMessages'),
                  onPressed: refreshingMessages || sending ? null : () async {
                    setDialogState(() { refreshingMessages = true; errorText = null; });
                    try {
                      final rows = await client
                          .from('marketplace_messages')
                          .select('id,sender_id,body,created_at')
                          .eq('conversation_id', conversationId!)
                          .order('created_at');
                      if (dialogContext.mounted) {
                        setDialogState(() => messages = rows
                            .map((row) => Map<String, dynamic>.from(row)).toList());
                      }
                    } catch (_) {
                      if (dialogContext.mounted) {
                        setDialogState(() => errorText = AppLocalizations(widget.locale).text('chatRefreshFailed'));
                      }
                    } finally {
                      if (dialogContext.mounted) setDialogState(() => refreshingMessages = false);
                    }
                  },
                  icon: refreshingMessages
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh),
                ),
              ],
            )),
            body: SafeArea(
              child: SizedBox(
              width: double.infinity,
              height: double.infinity,
              child: Column(
                children: [
                  Expanded(
                    child: messages.isEmpty
                        ? Center(child: Text(_formText('chatEmpty')))
                        : ListView.builder(
                            reverse: true,
                            itemCount: messages.length,
                            itemBuilder: (context, index) {
                              final message = messages[messages.length - 1 - index];
                              final mine = message['sender_id'] == user.id;
                              return Align(
                                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                                child: Container(
                                  constraints: BoxConstraints(
                                    maxWidth: ChatMessageUtils.bubbleMaxWidth(
                                      MediaQuery.sizeOf(context).width,
                                    ),
                                  ),
                                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                                  decoration: BoxDecoration(
                                    color: mine
                                        ? Theme.of(context).colorScheme.primaryContainer
                                        : Theme.of(context).colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.only(
                                      topLeft: const Radius.circular(17),
                                      topRight: const Radius.circular(17),
                                      bottomLeft: Radius.circular(mine ? 17 : 5),
                                      bottomRight: Radius.circular(mine ? 5 : 17),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.04),
                                        blurRadius: 5,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      SelectableText(message['body'].toString()),
                                      const SizedBox(height: 3),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          _formatMessageTime(message['created_at']),
                                          style: Theme.of(context).textTheme.labelSmall,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  if (errorText != null)
                    Text(errorText!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: messageController,
                          minLines: 1,
                          maxLines: 3,
                          maxLength: 4000,
                          enabled: !sending,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.send,
                          onChanged: (value) {
                            setDialogState(() {
                              draftMessage = value.trim();
                              if (errorText != null) errorText = null;
                            });
                          },
                          onSubmitted: (_) => sendMessage(),
                          decoration: InputDecoration(
                            hintText: _formText('messageHint'),
                            counterText: '',
                            filled: true,
                            fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
                            ),
                          ),
                        ),
                      ),
                      IconButton.filled(
                        tooltip: _formText('sendMessage'),
                        onPressed: sending || draftMessage.isEmpty ? null : sendMessage,
                        icon: sending
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.send),
                      ),
                    ],
                  ),
                  if (isBuyer && ChatMessageUtils.canRateSeller(messages, sellerId)) ...[
                  const Divider(),
                  Align(alignment: Alignment.centerLeft, child: Text(_formText('rateSeller'))),
                  Row(
                    children: [
                      for (var star = 1; star <= 5; star++)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: '${_formText('rateSeller')}: $star/5',
                          onPressed: ratingSaving ? null : () => setDialogState(() => rating = star),
                          icon: Icon(star <= rating ? Icons.star : Icons.star_border, color: Colors.amber),
                        ),
                      const Spacer(),
                      TextButton(
                        onPressed: rating == 0 || ratingSaving ? null : () async {
                          setDialogState(() => ratingSaving = true);
                          try {
                            await client.from('seller_response_ratings').upsert({
                              'conversation_id': conversationId,
                              'seller_id': sellerId,
                              'reviewer_id': user.id,
                              'rating': rating,
                            }, onConflict: 'conversation_id,reviewer_id');
                            if (dialogContext.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_formText('ratingSaved'))));
                            }
                          } catch (_) {
                            if (dialogContext.mounted) {
                              final language = widget.locale.languageCode;
                              setDialogState(() => errorText = language == 'ru'
                                  ? 'Не удалось сохранить оценку. Проверьте интернет.'
                                  : language == 'uz'
                                      ? 'Baho saqlanmadi. Internetni tekshiring.'
                                      : language == 'tg'
                                          ? 'Баҳо нигоҳ дошта нашуд. Интернетро санҷед.'
                                          : 'Баалоо сакталган жок. Интернетти текшериңиз.');
                            }
                          } finally {
                            if (dialogContext.mounted) setDialogState(() => ratingSaving = false);
                          }
                        },
                        child: Text(widget.locale.languageCode == 'ru'
                            ? 'Оценить'
                            : widget.locale.languageCode == 'uz'
                                ? 'Baholash'
                                : widget.locale.languageCode == 'tg'
                                    ? 'Баҳо додан'
                                    : 'Баалоо'),
                      ),
                    ],
                  ),                  ],
                  if (isBuyer && !messages.any((message) => message['sender_id'] == sellerId))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        AppLocalizations(widget.locale).text('sellerReplyRequired'),
                        style: Theme.of(dialogContext).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
            ),
          );
          },
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.locale.languageCode == 'ru'
              ? 'Не удалось открыть личные сообщения. Примените миграцию чата в Supabase.'
              : widget.locale.languageCode == 'uz'
                  ? 'Shaxsiy chat ochilmadi. Supabase chat migratsiyasini qo‘llang.'
                  : widget.locale.languageCode == 'tg'
                      ? 'Чати шахсӣ кушода нашуд. Муҳоҷирати чатро дар Supabase татбиқ кунед.'
                      : 'Жеке чат ачылган жок. Supabase чат миграциясын колдонуңуз.')),
        );
      }
    } finally {
      messageController.dispose();
    }
  }

  Future<void> _openSellerContact(String phone, {required bool whatsapp}) async {
    final internationalDigits = KyrgyzPhoneFormatter.internationalDigits(phone);
    if (internationalDigits.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_formText('noSellerPhone'))),
        );
      }
      return;
    }
    final uri = whatsapp
        ? Uri.parse('https://wa.me/$internationalDigits')
        : Uri(scheme: 'tel', path: '+$internationalDigits');
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_formText('contactOpenError'))),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_formText('contactOpenError'))),
        );
      }
    }
  }

  void _showPhotoViewer(List<String> photos, int initialIndex) {
    if (photos.isEmpty) return;
    var currentIndex = initialIndex;
    final pageController = PageController(initialPage: initialIndex);
    showDialog<void>(
      context: context,
      builder: (viewerContext) {
        final screenSize = MediaQuery.sizeOf(viewerContext);
        final viewerWidth = (screenSize.width - 32).clamp(0.0, 900.0);
        final viewerHeight = (screenSize.height * 0.86).clamp(240.0, 900.0);
        return StatefulBuilder(
          builder: (viewerContext, setViewerState) => Dialog(
            backgroundColor: Colors.black,
            insetPadding: const EdgeInsets.all(8),
            child: SizedBox(
              width: viewerWidth,
              height: viewerHeight,
              child: Stack(
                children: [
                  PageView.builder(
                    controller: pageController,
                    itemCount: photos.length,
                    onPageChanged: (index) =>
                        setViewerState(() => currentIndex = index),
                    itemBuilder: (context, index) => InteractiveViewer(
                      minScale: 1,
                      maxScale: 4,
                      child: Center(
                        child: Image.network(
                          photos[index],
                          key: ValueKey('listing_photo_fullscreen_image_$index'),
                          semanticLabel: '${_formText('photoPosition')} ${index + 1} / ${photos.length}',
                          gaplessPlayback: true,
                          cacheWidth: 1600,
                          fit: BoxFit.contain,
                          loadingBuilder: (context, child, progress) =>
                              progress == null
                                  ? child
                                  : const Center(
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                      ),
                                    ),
                          errorBuilder: (_, __, ___) => Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.broken_image_outlined, color: Colors.white, size: 64),
                                const SizedBox(height: 8),
                                Text(
                                  _formText('photoUnavailable'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (photos.length > 1 && currentIndex > 0)
                  Positioned(
                    left: 8,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IconButton.filledTonal(
                        key: const ValueKey('listing_photo_previous'),
                        tooltip: _formText('photoPrevious'),
                        onPressed: () => pageController.previousPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                        ),
                        icon: const Icon(Icons.chevron_left),
                      ),
                    ),
                  ),
                if (photos.length > 1 && currentIndex < photos.length - 1)
                  Positioned(
                    right: 8,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IconButton.filledTonal(
                        key: const ValueKey('listing_photo_next'),
                        tooltip: _formText('photoNext'),
                        onPressed: () => pageController.nextPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                        ),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ),
                  ),
                if (photos.length > 1)
                  Positioned(
                    bottom: 16,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Semantics(
                          liveRegion: true,
                          label: '${_formText('photoPosition')} ${currentIndex + 1} / ${photos.length}',
                          child: Text(
                            '${currentIndex + 1}/${photos.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton.filledTonal(
                    tooltip: _formText('photoClose'),
                    onPressed: () => Navigator.pop(viewerContext),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
          ),
        ),
        );
      },
    ).then((_) => pageController.dispose());
  }

  void _showListingDetails(_MarketListing listing) {
    var currentPhotoIndex = 0;
    final currentUserId = _supabaseClient?.auth.currentUser?.id;
    final isOwner = listing.sellerId != null
        ? listing.sellerId == currentUserId
        : currentUserId == null;
    final sellerStatsFuture = listing.sellerId != null && !isOwner
        ? _loadSellerPublicStats(listing.sellerId!)
        : null;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(listing.title),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${ListingSearchUtils.formatPrice(listing.price)} ${listing.currency}',
                style: Theme.of(dialogContext).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(dialogContext).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 10),
              if (_isVipSeller(listing)) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _vipBadge('vipListingBadge'),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  const Icon(Icons.category_outlined, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text(AppLocalizations(widget.locale).text(listing.category))),
                ],
              ),
              if (listing.createdAt != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.calendar_today_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text('${_formText('publishedAt')}: ${_formatDate(listing.createdAt!)}'),
                  ],
                ),
              ],
              if (listing.sellerId != null && !isOwner) ...[
                const SizedBox(height: 10),
                FutureBuilder<Map<String, dynamic>>(
                  future: sellerStatsFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return Row(children: [
                        const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                        const SizedBox(width: 8),
                        Flexible(child: Text(_sellerStatsText('loading'))),
                      ]);
                    }
                    if (snapshot.hasError || !snapshot.hasData) {
                      return Text(_sellerStatsText('unavailable'));
                    }
                    final stats = snapshot.data!;
                    final rating = (stats['average_rating'] as num?)?.toDouble() ?? 0;
                    final count = (stats['rating_count'] as num?)?.toInt() ?? 0;
                    final responses = (stats['response_count'] as num?)?.toInt() ?? 0;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(count == 0
                            ? '${_formText('sellerRating')}: ${_sellerStatsText('noRatings')}'
                            : '${_formText('sellerRating')}: ${rating.toStringAsFixed(1)} / 5 ($count)'),
                        if (responses > 0) Text(_responseTimeLabel(stats['average_response_minutes'])),
                      ],
                    );
                  },
                ),
              ],
              if (listing.photoUrls.isNotEmpty) ...[
                const SizedBox(height: 16),
                StatefulBuilder(
                  builder: (galleryContext, setGalleryState) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 210,
                        child: PageView.builder(
                          itemCount: listing.photoUrls.length,
                          onPageChanged: (index) =>
                              setGalleryState(() => currentPhotoIndex = index),
                          itemBuilder: (context, index) => GestureDetector(
                            onTap: () => _showPhotoViewer(listing.photoUrls, index),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                width: double.infinity,
                                height: double.infinity,
                                color: Colors.black12,
                                alignment: Alignment.center,
                                child: Center(
                                  child: Image.network(
                                    listing.photoUrls[index],
                                    key: ValueKey('listing_photo_gallery_image_$index'),
                                    semanticLabel: '${listing.title}, ${_formText('photoPosition')} ${index + 1} / ${listing.photoUrls.length}',
                                    gaplessPlayback: true,
                                    cacheWidth: 1000,
                                    fit: BoxFit.contain,
                                  loadingBuilder: (context, child, progress) =>
                                      progress == null
                                          ? child
                                          : const Center(
                                              child: CircularProgressIndicator(),
                                            ),
                                    errorBuilder: (_, __, ___) => Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.broken_image_outlined, size: 48),
                                          const SizedBox(height: 6),
                                          Text(_formText('photoUnavailable'), textAlign: TextAlign.center),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${currentPhotoIndex + 1}/${listing.photoUrls.length}',
                            style: Theme.of(dialogContext).textTheme.labelMedium,
                          ),
                          Text(
                            _formText('tapPhoto'),
                            style: Theme.of(dialogContext).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Text(_formText('description'), style: Theme.of(dialogContext).textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(listing.description.isEmpty ? _formText('noDescription') : listing.description),
              const SizedBox(height: 18),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.person_outline),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_formText('sellerContact'), style: Theme.of(dialogContext).textTheme.titleMedium)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (listing.sellerPhone.trim().isEmpty)
                        Text(_formText('noSellerPhone'))
                      else
                        Row(
                          children: [
                            Expanded(child: SelectableText(listing.sellerPhone)),
                            IconButton(
                              tooltip: _formText('copyPhone'),
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: listing.sellerPhone),
                                );
                                if (dialogContext.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(_formText('phoneCopied'))),
                                  );
                                }
                              },
                              icon: const Icon(Icons.copy_outlined),
                            ),
                          ],
                        ),
                      if ((listing.sellerId != null && !isOwner) ||
                          listing.sellerPhone.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (listing.sellerId != null && !isOwner)
                              FilledButton.icon(
                                key: const ValueKey('message_seller_button'),
                                onPressed: () => _openSellerChat(listing),
                                icon: const Icon(Icons.message_outlined),
                                label: Text(_formText('messageSeller')),
                              ),
                            if (listing.sellerPhone.trim().isNotEmpty) ...[
                              FilledButton.icon(
                                onPressed: () => _openSellerContact(listing.sellerPhone, whatsapp: false),
                                icon: const Icon(Icons.call),
                                label: Text(_formText('callSeller')),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _openSellerContact(listing.sellerPhone, whatsapp: true),
                                icon: const Icon(Icons.chat),
                                label: const Text('WhatsApp'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_formText('cancel')),
          ),
          if (isOwner) ...[
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                _deleteListing(listing);
              },
              child: Text(_formText('delete')),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                _showAddListingDialog(existing: listing);
              },
              child: Text(_formText('edit')),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations(widget.locale);
    final visibleListings = _visibleListings;

    if (_isAccountBlocked) {
      final t = AppLocalizations(widget.locale);
      return Scaffold(
        appBar: AppBar(title: Text(t.text('accountBlocked'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.gpp_bad_outlined, size: 64, color: Theme.of(context).colorScheme.error),
                const SizedBox(height: 16),
                Text(t.text('accountBlockedMessage'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                if (_accountRestrictionReason.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(_accountRestrictionReason, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(onPressed: _signOut, icon: const Icon(Icons.logout), label: Text(t.text('signOut'))),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('МАРКЕТ KG', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
        ),
        actions: [
          if (_supabaseClient?.auth.currentUser != null)
            IconButton(
              key: const ValueKey('sign_out_button'),
              tooltip: t.text('signOut'),
              onPressed: _signOut,
              icon: const Icon(Icons.logout),
            ),
          if (MediaQuery.sizeOf(context).width >= 600) ...[
            if (_supabaseClient?.auth.currentUser != null)
              IconButton(
                tooltip: _formText('messagesInbox'),
                onPressed: _showSellerInbox,
                icon: const Icon(Icons.markunread_outlined),
              ),
            IconButton(
              key: const ValueKey('favorites_filter_button'),
              tooltip: t.text('favorites'),
              onPressed: () => setState(() => _favoritesOnly = !_favoritesOnly),
              color: _favoritesOnly ? Theme.of(context).colorScheme.primary : null,
              icon: Icon(_favoritesOnly ? Icons.favorite : Icons.favorite_border),
            ),
          ],
          PopupMenuButton<String>(
            tooltip: _formText('more'),
            icon: const Icon(Icons.more_vert),
            onSelected: (value) {
              switch (value) {
                case 'profile':
                  _showProfileDialog();
                  break;
                case 'vip':
                  _showVipSubscriptionDialog();
                  break;
                case 'admin':
                  _showDispatcherCabinet();
                  break;
                case 'refresh':
                  if (!_isLoading) _refreshMarketplace();
                  break;
                case 'listings':
                  _showMyListingsCabinet();
                  break;
              }
            },
            itemBuilder: (context) => [
              if (_supabaseClient?.auth.currentUser != null)
                PopupMenuItem(
                  value: 'profile',
                  child: ListTile(
                    leading: const Icon(Icons.account_circle_outlined),
                    title: Text(t.text('myProfile')),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              PopupMenuItem(
                value: 'vip',
                child: ListTile(
                  leading: const Icon(Icons.workspace_premium_outlined),
                  title: Text(t.text('vipSubscription')),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              if (_isMarketplaceAdmin)
                PopupMenuItem(
                  value: 'admin',
                  child: ListTile(
                    leading: const Icon(Icons.admin_panel_settings_outlined),
                    title: Text(t.text('dispatcherCabinet')),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              PopupMenuItem(
                value: 'refresh',
                child: ListTile(
                  leading: const Icon(Icons.refresh),
                  title: Text(t.text('refreshListings')),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'listings',
                child: ListTile(
                  leading: const Icon(Icons.folder_open_outlined),
                  title: Text(_formText('cabinet')),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
          PopupMenuButton<String>(
            tooltip: t.text('language'),
            initialValue: widget.locale.languageCode,
            onSelected: widget.onLocaleChanged,
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'ky', child: Text('🇰🇬 Кыргызча')),
              PopupMenuItem(value: 'ru', child: Text('🇷🇺 Русский')),
              PopupMenuItem(value: 'uz', child: Text('🇺🇿 O‘zbekcha')),
              PopupMenuItem(value: 'tg', child: Text('🇹🇯 Тоҷикӣ')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: Text(widget.locale.languageCode.toUpperCase()),
              ),
            ),
          ),
        ]
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: LayoutBuilder(
              builder: (context, constraints) => ListView(
                padding: EdgeInsets.symmetric(
                  horizontal: constraints.maxWidth >= 600 ? 28 : 16,
                  vertical: 20,
                ),
                children: [
              Container(
                key: const ValueKey('home_welcome_banner'),
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  gradient: AppTheme.heroGradient,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.purple.withOpacity(0.35),
                      blurRadius: 28,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: -50,
                      top: -60,
                      child: _decorCircle(170),
                    ),
                    Positioned(
                      right: 40,
                      bottom: -80,
                      child: _decorCircle(130),
                    ),
                    Positioned(
                      left: -40,
                      bottom: -30,
                      child: _decorCircle(90),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 30,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.18),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.local_fire_department_rounded,
                                  color: Colors.white,
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Suluktu • Razzakov',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.95),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Semantics(
                            header: true,
                            child: Text(
                              t.text('welcome'),
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineMedium
                                  ?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    height: 1.1,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            t.text('tagline'),
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.85),
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Semantics(
                            label: t.text('search'),
                            textField: true,
                            child: TextField(
                              key: const ValueKey('home_search_field'),
                              controller: _searchController,
                              textInputAction: TextInputAction.search,
                              textCapitalization: TextCapitalization.none,
                              autocorrect: false,
                              onChanged: (value) =>
                                  setState(() => _searchQuery = value),
                              onSubmitted: (_) =>
                                  FocusScope.of(context).unfocus(),
                              decoration: InputDecoration(
                                hintText: t.text('search'),
                                prefixIcon: const Icon(Icons.search_rounded),
                                suffixIcon: _searchQuery.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: t.text('clearSearch'),
                                        onPressed: () {
                                          FocusScope.of(context).unfocus();
                                          _searchController.clear();
                                          setState(() => _searchQuery = '');
                                        },
                                        icon: const Icon(Icons.close_rounded),
                                      ),
                                filled: true,
                                fillColor: Colors.white,
                                contentPadding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              if (_isVipActive) ...[
                const SizedBox(height: 16),
                Card(
                  key: const ValueKey('vip_active_card'),
                  color: Theme.of(context).colorScheme.tertiaryContainer,
                  child: ListTile(
                    leading: const Icon(Icons.workspace_premium, size: 30),
                    title: Text(
                      widget.locale.languageCode == 'ru'
                          ? 'VIP-подписка активна'
                          : widget.locale.languageCode == 'uz'
                              ? 'VIP obuna faol'
                              : widget.locale.languageCode == 'tg'
                                  ? 'Обунаи VIP фаъол аст'
                                  : 'VIP жазылуусу активдүү',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: _vipUntil == null
                        ? null
                        : Text(
                            widget.locale.languageCode == 'ru'
                                ? 'Действует до: ${_formatDate(_vipUntil!)}'
                                : widget.locale.languageCode == 'uz'
                                    ? 'Amal qilish muddati: ${_formatDate(_vipUntil!)}'
                                    : widget.locale.languageCode == 'tg'
                                        ? 'Муҳлат то: ${_formatDate(_vipUntil!)}'
                                        : 'Мөөнөтү: ${_formatDate(_vipUntil!)}',
                          ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Text(_formText('featuredListings'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (visibleListings.isEmpty)
                Text(_formText('noFeaturedListings'))
              else
                NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is ScrollStartNotification && notification.dragDetails != null) {
                      _isFeaturedUserScrolling = true;
                    } else if (notification is ScrollEndNotification) {
                      _isFeaturedUserScrolling = false;
                    }
                    return false;
                  },
                  child: SizedBox(
                    height: 88,
                    child: ListView.separated(
                      controller: _featuredScrollController,
                    scrollDirection: Axis.horizontal,
                    itemCount: visibleListings.take(8).length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final listing = visibleListings[index];
                      return SizedBox(
                        width: 230,
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => _showListingDetails(listing),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Row(children: [
                                if (listing.photoUrls.isNotEmpty)
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Stack(
                                      children: [
                                        Image.network(
                                          listing.photoUrls.first,
                                          width: 58,
                                          height: 58,
                                          cacheWidth: 174,
                                          cacheHeight: 174,
                                          fit: BoxFit.contain,
                                          loadingBuilder: (context, child, progress) => progress == null
                                              ? child
                                              : Container(
                                                  width: 58,
                                                  height: 58,
                                                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                                  child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                                                ),
                                          errorBuilder: (_, __, ___) => Container(
                                            width: 58,
                                            height: 58,
                                            color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                            child: const Icon(Icons.image_not_supported_outlined),
                                          ),
                                        ),
                                        if (_isVipSeller(listing))
                                          Positioned(
                                            left: 2,
                                            top: 2,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 4,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFFFD76A),
                                                borderRadius: BorderRadius.circular(5),
                                                border: Border.all(
                                                  color: const Color(0xFF9A6800),
                                                  width: 0.7,
                                                ),
                                              ),
                                              child: const Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.workspace_premium,
                                                    size: 9,
                                                    color: Color(0xFF805500),
                                                  ),
                                                  SizedBox(width: 2),
                                                  Text(
                                                    'VIP',
                                                    style: TextStyle(
                                                      color: Color(0xFF805500),
                                                      fontSize: 8,
                                                      fontWeight: FontWeight.w900,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  )
                                else
                                  const Icon(Icons.campaign_outlined, size: 34),
                                const SizedBox(width: 10),
                                Expanded(child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(listing.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                                    Text('${ListingSearchUtils.formatPrice(listing.price)} ${listing.currency}', style: Theme.of(context).textTheme.labelMedium),
                                  ],
                                )),
                              ]),
                            ),
                          ),
                        ),
                      );
                    },
                    ),
                  ),
                ),
              const SizedBox(height: 22),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
                  Text(
                    t.text('categories'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton(
                        onPressed: () => setState(() => _selectedCategory = null),
                        child: Text(_formText('all')),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(() => _categoriesExpanded = !_categoriesExpanded);
                          unawaited(_persistHomePreferences());
                        },
                        child: Text(_formText(_categoriesExpanded ? 'categoriesCollapse' : 'categoriesExpand')),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                key: const ValueKey('home_categories_grid'),
                spacing: 10,
                runSpacing: 10,
                children: List.generate(_categoriesExpanded ? _categoryKeys.length : 4, (index) {
                  final key = _categoryKeys[index];
                  final selected = _selectedCategory == key;
                  return ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    avatar: Icon(
                      _categoryIcons[index],
                      size: 20,
                      color: selected
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    label: Text(
                      '${t.text(key)} (${_listingCountForCategory(key)})',
                      maxLines: 2,
                      softWrap: true,
                      overflow: TextOverflow.visible,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) {
                      FocusScope.of(context).unfocus();
                      setState(() {
                        _selectedCategory = selected ? null : key;
                        _categoriesExpanded = false;
                      });
                      unawaited(_persistHomePreferences());
                    },
                  );
                }),
              ),
              if (_selectedCategory != null || _favoritesOnly || _searchQuery.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (_selectedCategory != null)
                      InputChip(
                        avatar: const Icon(Icons.category_outlined, size: 18),
                        label: Text(
                          t.text(_selectedCategory!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onDeleted: () => setState(() => _selectedCategory = null),
                      ),
                    if (_favoritesOnly)
                      InputChip(
                        avatar: const Icon(Icons.favorite, size: 18),
                        label: Text(_formText('favorites')),
                        onDeleted: () => setState(() => _favoritesOnly = false),
                      ),
                    if (_searchQuery.trim().isNotEmpty)
                      InputChip(
                        avatar: const Icon(Icons.search, size: 18),
                        label: Text(_searchQuery.trim(), overflow: TextOverflow.ellipsis),
                        onDeleted: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      ),
                    TextButton.icon(
                      onPressed: _resetListingFilters,
                      icon: const Icon(Icons.filter_alt_off, size: 18),
                      label: Text(widget.locale.languageCode == 'ru'
                          ? 'Сбросить всё'
                          : widget.locale.languageCode == 'uz'
                              ? 'Hammasini tozalash'
                              : widget.locale.languageCode == 'tg'
                                  ? 'Ҳамаро пок кардан'
                                  : 'Баарын тазалоо'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 32),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t.text('latest'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  PopupMenuButton<String>(
                    key: const ValueKey('home_sort_menu'),
                    tooltip: t.text('sortListings'),
                    initialValue: _listingSortMode,
                    onSelected: (value) {
                      setState(() => _listingSortMode = value);
                      unawaited(_persistHomePreferences());
                    },
                    icon: const Icon(Icons.sort),
                    itemBuilder: (context) => [
                      PopupMenuItem(value: 'newest', child: Text(t.text('sortNewest'))),
                      PopupMenuItem(value: 'priceLow', child: Text(t.text('sortPriceLow'))),
                      PopupMenuItem(value: 'priceHigh', child: Text(t.text('sortPriceHigh'))),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Semantics(
                      liveRegion: true,
                      label: '${t.text('resultsFound')}: ${visibleListings.length}',
                      child: Text(
                        '${t.text('resultsFound')}: ${visibleListings.length}',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_isLoading && _listings.isNotEmpty) ...[
                const LinearProgressIndicator(minHeight: 2),
                const SizedBox(height: 8),
              ],
              if (_isLoading && _listings.isEmpty)
                const ListingShimmer(itemCount: 4)
              else if (visibleListings.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.storefront,
                          size: 42,
                          color: Color(0xFF6739D5),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _favoritesOnly
                              ? (_favoriteIds.isEmpty
                                  ? _formText('noFavorites')
                                  : _formText('noFavoriteMatches'))
                              : _listings.isEmpty
                                  ? t.text('empty')
                                  : _formText('noResults'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        if (_listings.isNotEmpty && visibleListings.isEmpty) ...[
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            key: const ValueKey('reset_listing_filters'),
                            onPressed: _resetListingFilters,
                            icon: const Icon(Icons.filter_alt_off),
                            label: Text(
                              t.text('resetSearchFilters'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              else
                ...visibleListings.map(
                  (listing) => Card(
                    key: ValueKey('listing_${listing.id}'),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      minLeadingWidth: 52,
                      leading: Semantics(
                        image: true,
                        label: listing.title,
                        child: listing.photoUrls.isNotEmpty
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Stack(
                                children: [
                                  Image.network(
                                    listing.photoUrls.first,
                                    width: 52,
                                    height: 52,
                                    cacheWidth: 180,
                                    cacheHeight: 180,
                                    fit: BoxFit.contain,
                                    loadingBuilder: (context, child, progress) =>
                                        progress == null
                                            ? child
                                            : const SizedBox(
                                                width: 52,
                                                height: 52,
                                                child: Center(
                                                  child: CircularProgressIndicator(strokeWidth: 2),
                                                ),
                                              ),
                                    errorBuilder: (_, __, ___) => const SizedBox(
                                      width: 52,
                                      height: 52,
                                      child: CircleAvatar(
                                        child: Icon(Icons.broken_image_outlined),
                                      ),
                                    ),
                                  ),
                                  if (_isVipSeller(listing))
                                    Positioned(
                                      left: 2,
                                      top: 2,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFD76A),
                                          borderRadius: BorderRadius.circular(5),
                                          border: Border.all(
                                            color: const Color(0xFF9A6800),
                                            width: 0.7,
                                          ),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.workspace_premium,
                                              size: 9,
                                              color: Color(0xFF805500),
                                            ),
                                            SizedBox(width: 2),
                                            Text(
                                              'VIP',
                                              style: TextStyle(
                                                color: Color(0xFF805500),
                                                fontSize: 8,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            )
                          : const CircleAvatar(child: Icon(Icons.inventory_2_outlined)),
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              listing.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),

                        ],
                      ),
                      isThreeLine: listing.createdAt != null || _isVipSeller(listing),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            listing.createdAt == null
                                ? '${t.text(listing.category)} • ${ListingSearchUtils.formatPrice(listing.price)} ${listing.currency}'
                                : '${t.text(listing.category)} • ${ListingSearchUtils.formatPrice(listing.price)} ${listing.currency}\n${_formText('publishedAt')}: ${_formatDate(listing.createdAt!)}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (_isVipSeller(listing)) ...[
                            const SizedBox(height: 4),
                            _vipBadge('vipListingBadge'),
                          ],
                        ],
                      ),
                      trailing: IconButton(
                        key: const ValueKey('favorite_button'),
                        tooltip: t.text(_favoriteIds.contains(listing.id) ? 'removeFavorite' : 'addFavorite'),
                        onPressed: () => _toggleFavorite(listing),
                        icon: Icon(
                          _favoriteIds.contains(listing.id) ? Icons.favorite : Icons.favorite_border,
                          color: _favoriteIds.contains(listing.id) ? Colors.red : null,
                        ),
                      ),
                      onTap: () => _showListingDetails(listing),
                    ),
                  ),
                ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: MediaQuery.sizeOf(context).width < 600
          ? NavigationBar(
              key: const ValueKey('home_bottom_navigation'),
              selectedIndex: _favoritesOnly ? 1 : 0,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.home_outlined),
                  selectedIcon: const Icon(Icons.home_rounded),
                  label: _formText('home'),
                ),
                NavigationDestination(
                  key: const ValueKey('favorites_bottom_destination'),
                  icon: const Icon(Icons.favorite_border_rounded),
                  selectedIcon: const Icon(Icons.favorite_rounded),
                  label: _formText('favorites'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.chat_bubble_outline_rounded),
                  selectedIcon: const Icon(Icons.chat_rounded),
                  label: _formText('messagesInbox'),
                ),
              ],
              onDestinationSelected: (index) {
                if (index == 0) {
                  setState(() => _favoritesOnly = false);
                } else if (index == 1) {
                  setState(() => _favoritesOnly = true);
                } else {
                  _showSellerInbox();
                }
              },
            )
          : null,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddListingDialog,
        icon: const Icon(Icons.add),
        label: Text(t.text('addListing')),
      ),
    );
  }
}

Widget _decorCircle(double size) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withOpacity(0.08),
      ),
    );
