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

import 'core/config/app_localizations.dart';
import 'core/theme/app_theme.dart';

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
      home: MarketHomePage(
        locale: _locale,
        onLocaleChanged: _setLocale,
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

class _MarketHomePageState extends State<MarketHomePage> {
  String get _accountKey => _supabaseClient?.auth.currentUser?.id ?? 'guest';
  String get _storageKey => 'market_listings_v1_$_accountKey';
  String get _favoritesStorageKey => 'market_favorites_v1_$_accountKey';

  final TextEditingController _searchController = TextEditingController();
  final List<_MarketListing> _listings = [];
  final Set<String> _favoriteIds = {};
  bool _isLoading = true;
  bool _favoritesOnly = false;
  String? _lastCloudSaveError;
  StreamSubscription<AuthState>? _authSubscription;
  String _activeAccountKey = 'guest';
  bool _isVipActive = false;
  bool _isMarketplaceAdmin = false;
  String _mbankPhone = '';
  String _paymentQrUrl = '';
  num _vipPrice = 1000;
  int _vipListingLimit = 0;
  int _vipListingUsed = 0;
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
    _refreshVipStatus();
    _refreshPaymentAndAdminState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showFirstLoginLanguageGuide());
  }

  Future<void> _handleAccountChanged(String accountKey) async {
    if (!mounted || accountKey == _activeAccountKey) return;
    _activeAccountKey = accountKey;
    setState(() {
      _isLoading = true;
      _listings.clear();
      _favoriteIds.clear();
      _favoritesOnly = false;
      _selectedCategory = null;
      _searchQuery = '';
      _searchController.clear();
      _isVipActive = false;
      _isMarketplaceAdmin = false;
      _mbankPhone = '';
      _paymentQrUrl = '';
      _vipPrice = 1000;
      _vipListingLimit = 0;
      _vipListingUsed = 0;
      _vipUntil = null;
    });
    await _loadListings(accountKey: accountKey);
    await _refreshVipStatus();
    await _refreshPaymentAndAdminState();
  }

  Future<void> _refreshVipStatus() async {
    final client = _supabaseClient;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      if (mounted) {
        setState(() {
          _isVipActive = false;
          _vipListingLimit = 0;
          _vipListingUsed = 0;
          _vipUntil = null;
        });
      }
      return;
    }
    try {
      final profile = await client
          .from('profiles')
          .select('is_vip,vip_until,vip_listing_limit,vip_listing_used')
          .eq('user_id', user.id)
          .maybeSingle();
      final untilValue = profile?['vip_until'];
      final until = untilValue is String ? DateTime.tryParse(untilValue) : null;
      final active = profile?['is_vip'] == true &&
          (until == null || until.isAfter(DateTime.now().toUtc()));
      if (!mounted || _accountKey != user.id) return;
      setState(() {
        _isVipActive = active;
        _vipListingLimit = (profile?['vip_listing_limit'] as num?)?.toInt() ?? 0;
        _vipListingUsed = (profile?['vip_listing_used'] as num?)?.toInt() ?? 0;
        _vipUntil = until;
      });
    } catch (_) {
      if (!mounted || _accountKey != user.id) return;
      setState(() {
        _isVipActive = false;
        _vipListingLimit = 0;
        _vipListingUsed = 0;
        _vipUntil = null;
      });
    }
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
                      fit: BoxFit.contain,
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
                        setDialogState(() => receiptFile = picked.files.single);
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
                          final extension = file.extension?.toLowerCase() ?? '';
                          final mimeType = extension == 'pdf' ? 'application/pdf' : (extension == 'jpg' || extension == 'jpeg') ? 'image/jpeg' : 'image/$extension';
                          final storagePath = '${user.id}/${DateTime.now().microsecondsSinceEpoch}.$extension';
                          if (file.bytes == null) throw Exception('RECEIPT_FILE_READ_FAILED');
                          await client.storage.from('vip-payment-receipts').uploadBinary(
                            storagePath,
                            file.bytes!,
                            fileOptions: FileOptions(contentType: mimeType, upsert: false),
                          );
                          await client.rpc(
                            'request_vip_subscription',
                            params: {
                              'p_payment_reference': referenceController.text.trim(),
                              'p_receipt_path': storagePath,
                            },
                          );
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
                            errorText = alreadyPending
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
    return raw.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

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
    var busy = false;
    String? feedback;
    final t = AppLocalizations(widget.locale);
    try {
      requests = await _loadAdminVipRequests();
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
          scrollable: true,
          title: Text(t.text('dispatcherCabinet')),
          content: SizedBox(
            width: 620,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                      fit: BoxFit.contain,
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
                                          fit: BoxFit.cover,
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
                                      const SizedBox(height: 5),
                                      Text(
                                        '${listing.price} ${listing.currency}',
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
      final saved = preferences.getString(listingsKey);
      _favoriteIds
        ..clear()
        ..addAll(preferences.getStringList(favoritesKey) ?? const []);
      if (saved != null) {
        final decoded = jsonDecode(saved) as List<dynamic>;
        final loaded = decoded
            .map((item) =>
                _MarketListing.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        if (!mounted || requestedAccountKey != _accountKey) return;
        setState(() => _listings.addAll(loaded));
      }
      final client = _supabaseClient;
      if (client?.auth.currentUser?.id == requestedAccountKey) {
        try {
          final rows = await client!
              .from('listings')
              .select()
              .or('expires_at.is.null,expires_at.gt.${DateTime.now().toUtc().toIso8601String()}')
              .order('created_at', ascending: false);
          final cloudListings = (rows as List)
              .map((row) => _MarketListing.fromJson(
                    Map<String, dynamic>.from(row as Map),
                  ))
              .toList();
          if (!mounted || requestedAccountKey != _accountKey) return;
          setState(() {
            _listings
              ..clear()
              ..addAll(cloudListings);
          });
          await _saveListings();
        } catch (_) {
          // Until the cloud table is configured, keep showing the local cache.
        }
      }
    } catch (_) {
      // A damaged or unavailable local cache must not prevent the app opening.
    } finally {
      if (mounted && requestedAccountKey == _accountKey) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<bool> _saveListings() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        _listings.map((listing) => listing.toJson()).toList(),
      );
      return await preferences.setString(_storageKey, encoded);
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
    final values = <String, dynamic>{
      'title': listing.title,
      'price': num.parse(listing.price.replaceAll(',', '.')),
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
    for (var i = 0; i < photos.length; i++) {
      final photo = photos[i];
      final extension = photo.name.contains('.')
          ? photo.name.split('.').last.toLowerCase()
          : 'jpg';
      final path = '${user.id}/$listingId/${DateTime.now().microsecondsSinceEpoch}_$i.$extension';
      await client.storage.from('listing-photos').uploadBinary(
            path,
            await photo.readAsBytes(),
            fileOptions: FileOptions(
              contentType: photo.mimeType ?? 'image/jpeg',
              upsert: true,
            ),
          );
      urls.add(client.storage.from('listing-photos').getPublicUrl(path));
    }
    return urls;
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

  Future<void> _saveFavorites() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(_favoritesStorageKey, _favoriteIds.toList());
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
      text: metadata['phone']?.toString() ?? user.phone ?? '',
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
                  maxLength: 30,
                  decoration: InputDecoration(labelText: phoneLabel),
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
                final phone = phoneController.text.trim();
                if (fullName.isEmpty || phone.isEmpty) {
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
    'electronics', 'home', 'clothing', 'transport', 'services',
    'food', 'realEstate', 'construction', 'beauty', 'education',
    'agriculture', 'kids', 'sports', 'animals', 'furniture', 'other',
  ];

  static const List<IconData> _categoryIcons = [
    Icons.phone_android, Icons.chair_alt, Icons.checkroom, Icons.directions_car,
    Icons.handyman, Icons.restaurant, Icons.home_work, Icons.construction,
    Icons.content_cut, Icons.school, Icons.agriculture, Icons.child_care,
    Icons.sports_soccer, Icons.pets, Icons.weekend, Icons.grid_view,
  ];

  @override
  void dispose() {
    _authSubscription?.cancel();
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
      'edit': 'Өзгөртүү',
      'delete': 'Өчүрүү',
      'confirmDelete': 'Бул жарыяны өчүрөсүзбү?',
      'deleted': 'Жарыя өчүрүлдү',
      'favorites': 'Тандалгандар',
      'noFavorites': 'Тандалган жарыялар азырынча жок.',
        'noFavoriteMatches': 'Тандалган жарыялар учурдагы издөө же чыпкаларга туура келбейт.',
      'sellerPhone': 'Сатуучунун телефону', 'invalidPhone': 'Телефон номерин туура жазыңыз', 'sellerContact': 'Сатуучу менен байланышуу', 'noSellerPhone': 'Сатуучу телефон номерин көрсөткөн эмес.', 'copyPhone': 'Номерди көчүрүү', 'phoneCopied': 'Телефон номери көчүрүлдү', 'callSeller': 'Чалуу', 'publishedAt': 'Жарыяланган күнү', 'tapPhoto': 'Сүрөттү чоңойтуу үчүн басыңыз', 'noDescription': 'Сүрөттөмө берилген эмес.', 'contactOpenError': 'Байланыш колдонмосун ачуу мүмкүн болгон жок.', 'listingSubjectChanged': 'Жарыянын темасын өзгөртүүгө болбойт. Башка товарды сатуу үчүн жаңы жарыя түзүңүз.'
      },
      'ru': {
        'title': 'Название',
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
      'edit': 'Изменить',
      'delete': 'Удалить',
      'confirmDelete': 'Удалить это объявление?',
      'deleted': 'Объявление удалено',
      'favorites': 'Избранное',
      'noFavorites': 'В избранном пока нет объявлений.',
        'noFavoriteMatches': 'Избранные объявления не подходят под текущий поиск или фильтры.',
      'sellerPhone': 'Телефон продавца', 'invalidPhone': 'Введите корректный номер телефона', 'sellerContact': 'Связаться с продавцом', 'noSellerPhone': 'Продавец не указал номер телефона.', 'copyPhone': 'Копировать номер', 'phoneCopied': 'Номер телефона скопирован', 'callSeller': 'Позвонить', 'publishedAt': 'Дата публикации', 'tapPhoto': 'Нажмите на фото, чтобы увеличить', 'noDescription': 'Описание не указано.', 'contactOpenError': 'Не удалось открыть приложение для связи.', 'listingSubjectChanged': 'Нельзя менять предмет продажи в уже опубликованном объявлении. Для другого товара или недвижимости создайте новое объявление.'
      },
      'uz': {
        'title': 'Nomi',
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
      'edit': 'Tahrirlash',
      'delete': 'O‘chirish',
      'confirmDelete': 'Bu e’lon o‘chirilsinmi?',
      'deleted': 'E’lon o‘chirildi',
      'favorites': 'Saralanganlar',
      'noFavorites': 'Hozircha saralangan e’lonlar yo‘q.',
        'noFavoriteMatches': 'Saralangan e’lonlar joriy qidiruv yoki filtrlarga mos kelmadi.',
      'sellerPhone': 'Sotuvchining telefoni', 'invalidPhone': 'Telefon raqamini to‘g‘ri kiriting', 'sellerContact': 'Sotuvchi bilan bog‘lanish', 'noSellerPhone': 'Sotuvchi telefon raqamini ko‘rsatmagan.', 'copyPhone': 'Raqamni nusxalash', 'phoneCopied': 'Telefon raqami nusxalandi', 'callSeller': 'Qo‘ng‘iroq qilish', 'publishedAt': 'E’lon sanasi', 'tapPhoto': 'Kattalashtirish uchun rasmni bosing', 'noDescription': 'Tavsif kiritilmagan.', 'contactOpenError': 'Aloqa ilovasini ochib bo‘lmadi.', 'listingSubjectChanged': 'Joylangan e’londagi sotilayotgan mahsulotni o‘zgartirib bo‘lmaydi. Boshqa mahsulot yoki uy-joy uchun yangi e’lon yarating.'
      },
      'tg': {
        'title': 'Ном',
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
      'edit': 'Таҳрир',
      'delete': 'Нест кардан',
      'confirmDelete': 'Ин эълонро нест мекунед?',
      'deleted': 'Эълон нест карда шуд',
      'favorites': 'Маҳбубҳо',
      'noFavorites': 'Ҳоло эълони маҳбуб нест.',
        'noFavoriteMatches': 'Эълонҳои маҳбуб ба ҷустуҷӯ ё филтрҳои ҷорӣ мувофиқат намекунанд.',
      'sellerPhone': 'Телефони фурӯшанда', 'invalidPhone': 'Рақами телефонро дуруст ворид кунед', 'sellerContact': 'Тамос бо фурӯшанда', 'noSellerPhone': 'Фурӯшанда рақами телефонро нишон надодааст.', 'copyPhone': 'Нусхабардории рақам', 'phoneCopied': 'Рақами телефон нусхабардорӣ шуд', 'callSeller': 'Занг задан', 'publishedAt': 'Санаи нашр', 'tapPhoto': 'Барои калон кардан ба сурат пахш кунед', 'noDescription': 'Тавсиф нишон дода нашудааст.', 'contactOpenError': 'Кушодани барномаи тамос имкон нашуд.', 'listingSubjectChanged': 'Мавзӯи фурӯшро дар эълони нашршуда иваз кардан мумкин нест. Барои моли дигар ё амволи ғайриманқул эълони нав созед.'
      },
    };
    return values[widget.locale.languageCode]?[key] ??
        values['ky']![key]!;
  }

  String get _publishingRules {
    switch (widget.locale.languageCode) {
      case 'ru':
        return 'ПРАВИЛА ПУБЛИКАЦИИ\n'
            '• Бесплатно: одно объявление на пользователя. Оно действует 20 дней; затем срок заканчивается, и для повторной публикации нужно создать новое объявление с нуля.\n'
            '• VIP-подписка стоит 1 000 сом. После её одобрения доступно 5 объявлений в течение 1 года.\n'
            '• Дополнительная оплата увеличивает лимит ещё на 5 объявлений за каждый оплаченный пакет.\n'
            '• Годовой срок отсчитывается с даты активации VIP.';
      case 'uz':
        return 'E’LON JOYLASH QOIDALARI\n'
            '• Bepul: har bir foydalanuvchiga bitta e’lon. U 20 kun amal qiladi; muddat tugagach, qayta joylash uchun yangi e’lonni boshidan yarating.\n'
            '• VIP obuna narxi 1 000 som. Tasdiqlangandan so‘ng 1 yil davomida 5 ta e’lon berish mumkin.\n'
            '• Qo‘shimcha to‘lov har bir paket uchun limitni yana 5 ta e’longa oshiradi.\n'
            '• Yillik muddat VIP faollashtirilgan kundan boshlanadi.';
      case 'tg':
        return 'ҚОИДАҲОИ ҶОЙГИРКУНИИ ЭЪЛОН\n'
            '• Ройгон: барои ҳар корбар як эълон. Он 20 рӯз амал мекунад; баъди анҷоми муҳлат барои нашри дубора эълони навро аз аввал созед.\n'
            '• Обунаи VIP 1 000 сом аст. Пас аз тасдиқ дар давоми 1 сол 5 эълон иҷозат аст.\n'
            '• Пардохти иловагӣ барои ҳар баста лимитро боз 5 эълон зиёд мекунад.\n'
            '• Муҳлати солона аз рӯзи фаъол шудани VIP ҳисоб мешавад.';
      default:
        return 'ЖАРЫЯ ЖАРЫЯЛОО ЭРЕЖЕЛЕРИ\n'
            '• Акысыз: ар бир колдонуучуга бир жарыя. Ал 20 күн иштейт; мөөнөт бүткөндөн кийин кайра жарыялоо үчүн жаңы жарыяны башынан түзүңүз.\n'
            '• VIP жазылуусу 1 000 сом турат. Бекитилгенден кийин 1 жыл ичинде 5 жарыя берүүгө болот.\n'
            '• Кошумча төлөм ар бир пакет үчүн лимитти дагы 5 жарыяга көбөйтөт.\n'
            '• Бир жылдык мөөнөт VIP активдешкен күндөн тартып эсептелет.';
    }
  }

  List<_MarketListing> get _visibleListings {
    final query = _searchQuery.trim().toLowerCase();
    final filtered = _listings.where((listing) {
      final matchesCategory = _selectedCategory == null ||
          listing.category == _selectedCategory;
      final searchableText = [
        listing.title,
        listing.description,
        listing.price,
        listing.currency,
        listing.sellerPhone,
        listing.category,
        AppLocalizations(widget.locale).text(listing.category),
      ].join(' ').toLowerCase();
      // Match phone numbers even when users omit spaces, +, or punctuation.
      final normalizedQuery = query.replaceAll(RegExp(r'\D'), '');
      final normalizedPhone = listing.sellerPhone.replaceAll(RegExp(r'\D'), '');
      final matchesPhone = normalizedQuery.length >= 3 &&
          normalizedPhone.contains(normalizedQuery);
      final matchesSearch = query.isEmpty ||
          searchableText.contains(query) || matchesPhone;
      final matchesFavorite = !_favoritesOnly || _favoriteIds.contains(listing.id);
      return matchesCategory && matchesSearch && matchesFavorite;
    }).toList();
    // The home section is labelled "Latest": always show newest publications first.
    filtered.sort((a, b) {
      final aDate = a.createdAt;
      final bDate = b.createdAt;
      if (aDate == null && bDate == null) return 0;
      if (aDate == null) return 1;
      if (bDate == null) return -1;
      return bDate.compareTo(aDate);
    });
    return filtered;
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
    final sellerPhoneController = TextEditingController(text: existing?.sellerPhone ?? '');
    String category = existing?.category ?? _categoryKeys.first;
    String currency = existing?.currency ?? 'KGS';
    final selectedPhotos = <XFile>[];
    final retainedPhotoUrls = [...?existing?.photoUrls];
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<_MarketListing>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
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
            width: 420,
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
                    if (isVip) ...[
                      Card(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text(
                            widget.locale.languageCode == 'ru'
                                ? 'VIP: осталось ${(_vipListingLimit - _vipListingUsed).clamp(0, _vipListingLimit)} из $_vipListingLimit объявлений.'
                                : widget.locale.languageCode == 'uz'
                                    ? 'VIP: $_vipListingLimit ta e’londan ${(_vipListingLimit - _vipListingUsed).clamp(0, _vipListingLimit)} ta qoldi.'
                                    : widget.locale.languageCode == 'tg'
                                        ? 'VIP: аз $_vipListingLimit эълон ${(_vipListingLimit - _vipListingUsed).clamp(0, _vipListingLimit)} боқӣ монд.'
                                        : 'VIP: $_vipListingLimit жарыядан ${(_vipListingLimit - _vipListingUsed).clamp(0, _vipListingLimit)} калды.',
                          ),
                        ),
                      ),
                    ],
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
                                fit: BoxFit.cover,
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
                              child: Image.file(File(photo.path), width: 76, height: 76, fit: BoxFit.cover),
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
                                imageQuality: 75,
                                maxWidth: 1600,
                                maxHeight: 1600,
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
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: _formText('price')),
                      validator: (value) {
                        final parsed = num.tryParse((value ?? '').trim().replaceAll(',', '.'));
                        return parsed == null || parsed <= 0
                            ? _formText('invalidPrice')
                            : null;
                      },
                    ),
                    const SizedBox(height: 12),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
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
                      value: category,
                      decoration: InputDecoration(
                        labelText: _formText('chooseCategory'),
                      ),
                      items: _categoryKeys
                          .map((key) => DropdownMenuItem(
                                value: key,
                                child: Text(AppLocalizations(widget.locale).text(key)),
                              ))
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => category = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: sellerPhoneController,
                      maxLength: 30,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: _formText('sellerPhone'),
                        hintText: '+996 700 123 456',
                        prefixIcon: const Icon(Icons.phone_outlined),
                      ),
                      validator: (value) {
                        final phone = (value ?? '').trim();
                        if (phone.isEmpty) return null;
                        return phone.replaceAll(RegExp(r'\D'), '').length < 7
                            ? _formText('invalidPhone') : null;
                      },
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
        final lang = widget.locale.languageCode;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
          lang == 'ru' ? 'Не удалось загрузить фотографии. Проверьте настройки хранилища Supabase.' : lang == 'uz' ? 'Rasmlarni yuklab bo‘lmadi. Supabase Storage sozlamalarini tekshiring.' : lang == 'tg' ? 'Боркунии суратҳо ноком шуд. Танзимоти Supabase Storage-ро санҷед.' : 'Сүрөттөр жүктөлгөн жок. Supabase Storage жөндөөлөрүн текшериңиз.'
        )));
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
      if ((_lastCloudSaveError ?? '').contains('VIP_LISTING_LIMIT')) {
        await _refreshVipStatus();
      }
      if (!mounted) return;
      final language = widget.locale.languageCode;
      final error = _lastCloudSaveError ?? '';
      final message = error.contains('VIP_LISTING_LIMIT')
          ? language == 'ru'
              ? 'Лимит VIP исчерпан. Доступные объявления закончились.'
              : language == 'uz'
                  ? 'VIP limiti tugadi. E’lonlar soni tugagan.'
                  : language == 'tg'
                      ? 'Лимити VIP ба анҷом расид.'
                      : 'VIP лимити бүттү. Жарыя берүү укугуңуз түгөндү.'
          : error.contains('LISTING_CATEGORY_IMMUTABLE')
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
              : language == 'ru'
                  ? 'Не удалось опубликовать объявление на сервере. Проверьте подключение и настройки.'
                  : language == 'uz'
                      ? 'E’lon serverga joylanmadi. Internet va sozlamalarni tekshiring.'
                      : language == 'tg'
                          ? 'Эълон дар сервер нашр нашуд. Пайвастшавӣ ва танзимотро санҷед.'
                          : 'Жарыя серверге жарыяланган жок. Интернетти жана жөндөөлөрдү текшериңиз.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      return;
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
    setState(() {
      _listings.removeWhere((item) => item.id == listing.id);
      _favoriteIds.remove(listing.id);
    });
    await _saveListings();
    await _saveFavorites();
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_formText('deleted'))),
    );
  }

  Future<void> _openSellerContact(String phone, {required bool whatsapp}) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (phone.trim().isEmpty || (whatsapp && digits.isEmpty)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_formText('noSellerPhone'))),
        );
      }
      return;
    }
    final uri = whatsapp
        ? Uri.parse('https://wa.me/$digits')
        : Uri(scheme: 'tel', path: phone.trim());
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
      builder: (viewerContext) => StatefulBuilder(
        builder: (viewerContext, setViewerState) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(8),
          child: SizedBox(
            width: 900,
            height: 650,
            child: Stack(
              children: [
                PageView.builder(
                  controller: pageController,
                  itemCount: photos.length,
                  onPageChanged: (index) =>
                      setViewerState(() => currentIndex = index),
                  itemBuilder: (context, index) => Center(
                    child: InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 4,
                      child: Image.network(
                        photos[index],
                        fit: BoxFit.contain,
                        loadingBuilder: (context, child, progress) =>
                            progress == null
                                ? child
                                : const CircularProgressIndicator(
                                    color: Colors.white,
                                  ),
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white,
                          size: 64,
                        ),
                      ),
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
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton.filledTonal(
                    onPressed: () => Navigator.pop(viewerContext),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).then((_) => pageController.dispose());
  }

  void _showListingDetails(_MarketListing listing) {
    var currentPhotoIndex = 0;
    final currentUserId = _supabaseClient?.auth.currentUser?.id;
    final isOwner = listing.sellerId != null
        ? listing.sellerId == currentUserId
        : currentUserId == null;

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
                '${listing.price} ${listing.currency}',
                style: Theme.of(dialogContext).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(dialogContext).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 10),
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
                              child: Image.network(
                                listing.photoUrls[index],
                                fit: BoxFit.cover,
                                loadingBuilder: (context, child, progress) =>
                                    progress == null
                                        ? child
                                        : const Center(
                                            child: CircularProgressIndicator(),
                                          ),
                                errorBuilder: (_, __, ___) => const Center(
                                  child: Icon(Icons.broken_image_outlined, size: 48),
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
                      else ...[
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
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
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

    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('МАРКЕТ KG'),
        ),
        actions: [
          if (_supabaseClient?.auth.currentUser != null) ...[
            IconButton(
              tooltip: widget.locale.languageCode == 'ru' ? 'Мой профиль' : widget.locale.languageCode == 'uz' ? 'Mening profilim' : widget.locale.languageCode == 'tg' ? 'Профили ман' : 'Менин профилим',
              onPressed: _showProfileDialog,
              icon: const Icon(Icons.account_circle_outlined),
            ),
            IconButton(
              tooltip: widget.locale.languageCode == 'ru' ? 'Выйти из аккаунта' : widget.locale.languageCode == 'uz' ? 'Hisobdan chiqish' : widget.locale.languageCode == 'tg' ? 'Баромадан' : 'Аккаунттан чыгуу',
              onPressed: _signOut,
              icon: const Icon(Icons.logout),
            ),
          ],
          IconButton(
            tooltip: AppLocalizations(widget.locale).text('vipSubscription'),
            onPressed: _showVipSubscriptionDialog,
            icon: const Icon(Icons.workspace_premium_outlined),
          ),
          if (_isMarketplaceAdmin)
            IconButton(
              tooltip: AppLocalizations(widget.locale).text('dispatcherCabinet'),
              onPressed: _showDispatcherCabinet,
              icon: const Icon(Icons.admin_panel_settings_outlined),
            ),
          IconButton(
            tooltip: widget.locale.languageCode == 'ru'
                ? 'Обновить объявления'
                : widget.locale.languageCode == 'uz'
                    ? 'E’lonlarni yangilash'
                    : widget.locale.languageCode == 'tg'
                        ? 'Нав кардани эълонҳо'
                        : 'Жарыяларды жаңыртуу',
            onPressed: _isLoading ? null : _refreshMarketplace,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: _formText('cabinet'),
            onPressed: _showMyListingsCabinet,
            icon: const Icon(Icons.folder_open_outlined),
          ),
          IconButton(
            key: const ValueKey('favorites_filter_button'),
            tooltip: _formText('favorites'),
            onPressed: () => setState(() => _favoritesOnly = !_favoritesOnly),
            color: _favoritesOnly ? Theme.of(context).colorScheme.primary : null,
            icon: Icon(_favoritesOnly ? Icons.favorite : Icons.favorite_border),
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
        ],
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
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF6739D5), Color(0xFFFF762E)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.text('welcome'),
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      t.text('tagline'),
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onChanged: (value) => setState(() => _searchQuery = value),
                      decoration: InputDecoration(
                        hintText: t.text('search'),
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _searchQuery.isEmpty
                            ? null
                            : IconButton(
                                tooltip: widget.locale.languageCode == 'ru' ? 'Очистить поиск' : widget.locale.languageCode == 'uz' ? 'Qidiruvni tozalash' : widget.locale.languageCode == 'tg' ? 'Пок кардани ҷустуҷӯ' : 'Издөөнү тазалоо',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                                icon: const Icon(Icons.close),
                              ),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_isVipActive) ...[
                const SizedBox(height: 16),
                Card(
                  key: const ValueKey('vip_quota_card'),
                  color: Theme.of(context).colorScheme.tertiaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        const Icon(Icons.workspace_premium, size: 30),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.locale.languageCode == 'ru'
                                    ? 'VIP-подписка активна'
                                    : widget.locale.languageCode == 'uz'
                                        ? 'VIP obuna faol'
                                        : widget.locale.languageCode == 'tg'
                                            ? 'Обунаи VIP фаъол аст'
                                            : 'VIP жазылуусу активдүү',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                widget.locale.languageCode == 'ru'
                                    ? 'Осталось: ${(_vipListingLimit - _vipListingUsed).clamp(0, _vipListingLimit)} из $_vipListingLimit объявлений'
                                    : widget.locale.languageCode == 'uz'
                                        ? 'Qolgan: ${(_vipListingLimit - _vipListingUsed).clamp(0, _vipListingLimit)} / $_vipListingLimit e’lon'
                                        : widget.locale.languageCode == 'tg'
                                            ? 'Боқимонда: ${(_vipListingLimit - _vipListingUsed).clamp(0, _vipListingLimit)} аз $_vipListingLimit эълон'
                                            : 'Калганы: ${(_vipListingLimit - _vipListingUsed).clamp(0, _vipListingLimit)} / $_vipListingLimit жарыя',
                              ),
                              if (_vipUntil != null)
                                Text(
                                  widget.locale.languageCode == 'ru'
                                      ? 'Действует до: ${_formatDate(_vipUntil!)}'
                                      : widget.locale.languageCode == 'uz'
                                          ? 'Amal qilish muddati: ${_formatDate(_vipUntil!)}'
                                          : widget.locale.languageCode == 'tg'
                                              ? 'Муҳлат то: ${_formatDate(_vipUntil!)}'
                                              : 'Мөөнөтү: ${_formatDate(_vipUntil!)}',
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t.text('categories'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _selectedCategory = null),
                    child: Text(_formText('all')),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: List.generate(_categoryKeys.length, (index) {
                  final key = _categoryKeys[index];
                  final selected = _selectedCategory == key;
                  return ChoiceChip(
                    selected: selected,
                    avatar: Icon(_categoryIcons[index], size: 18),
                    label: Text('${t.text(key)} (${_listings.where((item) => item.category == key).length})'),
                    onSelected: (_) => setState(() {
                      _selectedCategory = selected ? null : key;
                    }),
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
                        label: Text(t.text(_selectedCategory!)),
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
                      onPressed: () {
                        _searchController.clear();
                        setState(() {
                          _searchQuery = '';
                          _selectedCategory = null;
                          _favoritesOnly = false;
                        });
                      },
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
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      widget.locale.languageCode == 'ru'
                          ? 'Найдено: ${visibleListings.length}'
                          : widget.locale.languageCode == 'uz'
                              ? 'Topildi: ${visibleListings.length}'
                              : widget.locale.languageCode == 'tg'
                                  ? 'Ёфт шуд: ${visibleListings.length}'
                                  : 'Табылды: ${visibleListings.length}',
                      style: Theme.of(context).textTheme.labelMedium,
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
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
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
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _searchQuery = '';
                                _selectedCategory = null;
                                _favoritesOnly = false;
                              });
                            },
                            icon: const Icon(Icons.filter_alt_off),
                            label: Text(
                              widget.locale.languageCode == 'ru'
                                  ? 'Сбросить поиск и фильтры'
                                  : widget.locale.languageCode == 'uz'
                                      ? 'Qidiruv va filtrlarni tozalash'
                                      : widget.locale.languageCode == 'tg'
                                          ? 'Пок кардани ҷустуҷӯ ва филтрҳо'
                                          : 'Издөөнү жана чыпкаларды тазалоо',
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
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      leading: listing.photoUrls.isNotEmpty
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                listing.photoUrls.first,
                                width: 52,
                                height: 52,
                                cacheWidth: 180,
                                cacheHeight: 180,
                                fit: BoxFit.cover,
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
                                errorBuilder: (_, __, ___) => const CircleAvatar(
                                  child: Icon(Icons.broken_image_outlined),
                                ),
                              ),
                            )
                          : const CircleAvatar(child: Icon(Icons.inventory_2_outlined)),
                      title: Text(
                        listing.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        listing.createdAt == null
                            ? '${t.text(listing.category)} • ${listing.price} ${listing.currency}'
                            : '${t.text(listing.category)} • ${listing.price} ${listing.currency}\\n${_formText('publishedAt')}: ${_formatDate(listing.createdAt!)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        key: const ValueKey('favorite_button'),
                        tooltip: _favoriteIds.contains(listing.id)
                            ? widget.locale.languageCode == 'ru'
                                ? 'Убрать из избранного'
                                : widget.locale.languageCode == 'uz'
                                    ? 'Saralanganlardan olib tashlash'
                                    : widget.locale.languageCode == 'tg'
                                        ? 'Аз маҳбубҳо хориҷ кардан'
                                        : 'Тандалгандардан алып салуу'
                            : widget.locale.languageCode == 'ru'
                                ? 'В избранное'
                                : widget.locale.languageCode == 'uz'
                                    ? 'Saralanganlarga qo‘shish'
                                    : widget.locale.languageCode == 'tg'
                                        ? 'Ба маҳбубҳо илова кардан'
                                        : 'Тандалгандарга кошуу',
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddListingDialog,
        icon: const Icon(Icons.add),
        label: Text(t.text('addListing')),
      ),
    );
  }
}
