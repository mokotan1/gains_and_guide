import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/repository_providers.dart';
import '../application/nutrition_providers.dart';
import '../data/mfds_food_catalog.dart';
import '../data/barcode_products.dart';
import 'barcode_panel.dart';
import '../domain/food_entry.dart';
import '../domain/food_scan.dart';
import '../domain/food_search_filter.dart';
import 'food_label_review.dart';
import 'macro_food_picker.dart';
import 'nutrient_breakdown_widgets.dart';

const _camera = MethodChannel('gains_and_guide/food_camera');

final _recentLabels = FutureProvider.autoDispose<List<FoodReference>>((ref) {
  final user = ref.watch(userIdentityProvider).userId;
  return ref.watch(nutritionRepositoryProvider).recentLabels(user);
});

class FoodScanScreen extends ConsumerStatefulWidget {
  const FoodScanScreen({super.key, this.initialName = ''});
  final String initialName;
  @override
  ConsumerState<FoodScanScreen> createState() => _FoodScanScreenState();
}

class _FoodScanScreenState extends ConsumerState<FoodScanScreen>
    with WidgetsBindingObserver {
  MethodChannel? _view;
  int _cameraGeneration = 0;
  LabelReading? _reading;
  Uint8List? _photo;
  bool _ready = false, _shooting = false, _curved = false, _failed = false;
  bool? _allowed, _macro;
  String? _quality;
  bool _label = false, _active = true, _reviewing = false;
  bool _barcode = false, _looking = false, _offline = false, _finishing = false;
  String? _code;
  bool _scanned = false;
  ProductIssue? _productIssue;
  IncompleteProduct? _productHint;
  List<IncompleteProduct> _choices = const [];
  FoodReference? _product;
  FoodReference? _savedProduct;
  bool _onlineMissing = false;
  int _lookupId = 0;
  String _name = '';
  CameraFoodCatalog _catalog = CameraFoodCatalog([]);
  bool _pinned = false, _browsing = false;
  String? _error;
  List<String> _names = [];
  List<FoodReference> _matches = [];
  final _cache = <String, List<FoodReference>>{};
  int _empty = 0;
  String? _candidate;
  int _streak = 0;

  @override
  void initState() {
    super.initState();
    _label = widget.initialName.isNotEmpty;
    WidgetsBinding.instance.addObserver(this);
    _request();
  }

  Future<void> _request() async {
    bool granted = false;
    try {
      granted = await _camera.invokeMethod<bool>('request') == true;
    } on Exception {
      granted = false;
    }
    if (mounted) setState(() => _allowed = granted);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    _syncMode();
  }

  Future<void> _syncMode() async {
    final view = _view;
    final mode = !_active ||
            _reviewing ||
            _browsing ||
            (_barcode && _code != null) ||
            (!_label && _pinned)
        ? 'paused'
        : _barcode
            ? 'barcode'
            : _label
                ? 'label'
                : 'food';
    try {
      await view?.invokeMethod<void>('mode', mode);
    } on Exception {
      if (mounted && _view == view) _fail('camera');
    }
  }

  void _disconnect() {
    _view?.setMethodCallHandler(null);
    _view = null;
    _macro = null;
    _ready = false;
  }

  void _fail(String reason) {
    _disconnect();
    setState(() {
      _error = reason;
      _shooting = false;
      _photo = null;
    });
  }

  Future<void> _shoot() async {
    final view = _view;
    if (view == null || !_ready || !_label || _shooting || !_active) return;
    setState(() {
      _quality = null;
      _shooting = true;
      _failed = false;
    });
    try {
      final passes = await view
          .invokeListMethod<String>('capture', _curved)
          .timeout(const Duration(seconds: 30));
      if (!mounted || view != _view) return;
      if (passes == null || _photo == null) throw const FormatException();
      final reading = LabelReading.fromPhoto(passes, macrosOnly: true);
      _disconnect();
      setState(() {
        _reading = reading;
        _shooting = false;
      });
    } on Exception {
      if (!mounted || view != _view) return;
      _disconnect();
      setState(() {
        _photo = null;
        _shooting = false;
        _failed = true;
        _cameraGeneration++;
      });
    }
  }

  Future<void> _focus(Offset point, Size size) async {
    if (size.isEmpty) return;
    try {
      await _view?.invokeMethod<void>('focus', {
        'x': point.dx / size.width,
        'y': point.dy / size.height,
      });
    } on Exception {
      // A camera without tap-to-focus can keep using autofocus.
    }
  }

  Future<void> _setMacro(bool value) async {
    final view = _view;
    if (!_ready || !(_label || _barcode) || _shooting || view == null) return;
    try {
      await view.invokeMethod<void>('macro', value);
    } on Exception {
      if (mounted && view == _view) setState(() => _macro = null);
    }
  }

  void _created(int id) {
    _view?.setMethodCallHandler(null);
    _view = MethodChannel('gains_and_guide/scan/$id')
      ..setMethodCallHandler(_receive);
    _syncMode();
  }

  Future<void> _receive(MethodCall call) async {
    if (!mounted || _reviewing) return;
    if (call.method == 'photo' && _shooting) {
      setState(() => _photo = call.arguments as Uint8List);
      return;
    }
    if (call.method == 'quality' && _shooting) {
      _quality = call.arguments as String?;
      return;
    }
    if (call.method == 'macro' && (_label || _barcode)) {
      setState(() => _macro = call.arguments as bool?);
      return;
    }
    if (call.method == 'catalog') {
      setState(() => _catalog = CameraFoodCatalog(call.arguments as List));
      return;
    }
    if (!_active) return;
    if (call.method == 'error') {
      _fail(call.arguments as String);
    } else if (call.method == 'ready' && (_label || _barcode)) {
      setState(() => _ready = true);
    } else if (call.method == 'barcode' && _barcode && _code == null) {
      await _lookupCode(call.arguments as String, scanned: true);
    } else if (call.method == 'food' &&
        !_label &&
        !_barcode &&
        !_pinned &&
        !_browsing) {
      final detections = (call.arguments as List).cast<Map>();
      final names = _catalog.candidates(detections);
      if (names.isEmpty) {
        _candidate = null;
        if (++_empty >= 3 && _name.isNotEmpty) {
          setState(() {
            _names = [];
            _name = '';
            _matches = [];
          });
        }
        return;
      }
      _empty = 0;
      _streak = _candidate == names.first ? _streak + 1 : 1;
      _candidate = names.first;
      final score = (detections.first['score'] as num?) ?? 0;
      if (_streak < 2 && score < .75) return;
      if (!listEquals(_names, names)) setState(() => _names = names);
      if (_name != names.first) await _lookup(names.first);
    }
  }

  Future<void> _chooseFood() async {
    _browsing = true;
    _syncMode();
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          CameraFoodPicker(names: _catalog.queries.keys.toList()..sort()),
    );
    if (!mounted) return;
    _browsing = false;
    if (result == null) {
      _syncMode();
    } else {
      _pin(result);
    }
  }

  void _pin(String name) {
    _pinned = true;
    if (!_names.contains(name)) _names = [name];
    _syncMode();
    _lookup(name);
  }

  Future<void> _lookup(String name) async {
    setState(() {
      _name = name;
      _matches = _cache[name] ?? [];
    });
    if (_cache.containsKey(name)) return;
    try {
      final result = await ref.read(mfdsFoodCatalogProvider).search(
          _catalog.queries[name] ?? name,
          offset: 0,
          filter: const FoodSearchFilter());
      _cache[name] = result.items.take(10).toList();
      if (mounted && !_label && !_barcode && name == _name) {
        setState(() => _matches = _cache[name]!);
      }
    } on Exception {
      if (mounted && !_label && !_barcode && name == _name) {
        _fail('search');
      }
    }
  }

  Future<void> _lookupCode(String code,
      {bool refresh = false, bool scanned = false}) async {
    if (!validBarcode(code) || _looking || !_barcode) return;
    final id = ++_lookupId;
    _disconnect();
    setState(() {
      _looking = true;
      _onlineMissing = false;
      _savedProduct = null;
      _offline = false;
      _code = code;
      if (!refresh) _scanned = scanned;
      _productIssue = null;
      _productHint = null;
      _choices = const [];
    });
    _syncMode();
    FoodReference? found;
    ProductIssue? issue;
    IncompleteProduct? hint;
    List<IncompleteProduct> choices = const [];
    var offline = false;
    try {
      found = await ref
          .read(barcodeProductsProvider)
          .find(code, refresh: refresh, scanned: _scanned);
    } on ProductChoices catch (candidates) {
      issue = ProductIssue.ambiguous;
      choices = candidates.items;
    } on IncompleteProduct catch (candidate) {
      issue = ProductIssue.incomplete;
      hint = candidate;
    } on ProductIssue catch (reason) {
      issue = reason;
    } on Exception {
      offline = true;
    }
    if (!mounted || id != _lookupId) return;
    setState(() {
      _looking = false;
      _offline = offline;
      _onlineMissing = refresh && !offline && found == null && issue == null;
      _productIssue = issue;
      _product = found ?? _product;
      _productHint = hint;
      _choices = choices;
    });
  }

  Future<void> _finish(FoodReference food) async {
    if (_finishing) return;
    final code = _code;
    if (code != null) {
      setState(() => _finishing = true);
      final saved =
          await ref.read(barcodeProductsProvider).remember(code, food);
      if (!mounted) return;
      if (!saved) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('바코드 저장에 실패했어요. 이번 식단에는 사용할 수 있어요.')));
      }
    }
    if (mounted) Navigator.pop(context, food);
  }

  void _change(bool label, {bool barcode = false, bool link = false}) {
    if (_shooting || _finishing) return;
    setState(() {
      _lookupId++;
      _barcode = barcode;
      _looking = _offline = false;
      if (!link) _code = null;
      _productIssue = null;
      if (!link) _productHint = null;
      _choices = const [];
      _product = null;
      _savedProduct = null;
      _onlineMissing = false;
      _ready = false;
      _failed = false;
      _photo = null;
      _reading = null;
      _macro = null;
      _quality = null;
      _label = label;
      _pinned = false;
      _names = [];
      _name = '';
      _matches = [];
      _error = null;
      _empty = 0;
      _candidate = null;
    });
    _syncMode();
  }

  void _manualMacros() {
    _disconnect();
    setState(() {
      _shooting = false;
      _reading = LabelReading.fromPhoto([]);
      _quality = null;
    });
  }

  Future<void> _review([ScannedLabel? edited]) => _openReview(edited);

  Future<void> _reviewReference() async {
    final hint = _productHint;
    final refData = hint?.reference;
    if (!_barcode ||
        _product != null ||
        hint == null ||
        hint.code != _code ||
        refData == null ||
        _productIssue != ProductIssue.incomplete) {
      return;
    }
    await _openReview(
        ScannedLabel(hint.name, refData.basis, refData.unit, refData.kcal,
            refData.macros, false),
        barcodeReference: true);
  }

  Future<void> _openReview(ScannedLabel? edited,
      {bool barcodeReference = false}) async {
    if (_reviewing || _shooting || _looking || _finishing) return;
    final reading = _label ? _reading : null;
    final p = _barcode ? _product : null;
    _disconnect();
    setState(() => _reviewing = true);
    final food = await Navigator.of(context).push<FoodReference>(
        MaterialPageRoute(
            builder: (_) => FoodLabelReview(
                text: reading?.text ?? '',
                barcodeReference: barcodeReference,
                manufacturer: barcodeReference
                    ? _productHint?.manufacturer
                    : p?.manufacturer,
                reading: p == null
                    ? edited ?? reading?.label
                    : ScannedLabel(p.name, p.basisQuantity, p.unit,
                        p.basisCalories, p.nutrients.perBasis, false),
                initialName: _productHint?.name ??
                    (_name.isEmpty ? widget.initialName : _name))));
    if (!mounted) return;
    if (food != null) {
      await _finish(food);
      return;
    }
    setState(() {
      _reviewing = false;
      _pinned = false;
      _error = null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_reading case final reading?) {
      void retake() => _change(true, link: _code != null);
      return PopScope<FoodReference>(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) retake();
          },
          child: MacroFoodPicker(
            label: reading.label,
            photo: _photo,
            quality: _quality,
            linkingBarcode: _code != null,
            onRetake: retake,
            onReview: _review,
            // A similar food is not a confirmed product for this barcode.
            onSelect: (food) => Navigator.pop(context, food),
          ));
    }
    // A recent label belongs to a different product until explicitly verified.
    final recent = _code == null && ((_label && !_shooting) || _barcode)
        ? ref.watch(_recentLabels).valueOrNull ?? const <FoodReference>[]
        : const <FoodReference>[];
    final hint = _barcode
        ? '바코드를 가로로 맞추고 눌러서 초점을 잡아 주세요'
        : _label
            ? '탄수화물·단백질·지방이 한 번에 보이게 찍어 주세요'
            : _pinned
                ? '선택한 음식의 종류와 양을 확인해 주세요'
                : '음식 한 가지를 가운데에 맞춰 주세요';
    return Scaffold(
        appBar: AppBar(title: const Text('카메라로 추가')),
        body: SafeArea(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, label: Text('음식')),
                      ButtonSegment(value: 1, label: Text('영양표')),
                      ButtonSegment(value: 2, label: Text('바코드')),
                    ],
                    selected: {
                      _barcode
                          ? 2
                          : _label
                              ? 1
                              : 0
                    },
                    onSelectionChanged: _shooting || _finishing
                        ? null
                        : (s) => _change(s.first == 1, barcode: s.first == 2),
                  ))),
          if (_label && _code != null)
            Text('바코드 $_code 에 연결', style: theme.textTheme.bodySmall),
          if (_allowed == true &&
              _error == null &&
              !_reviewing &&
              !(_barcode && _code != null))
            Expanded(
                flex: 6,
                child: ColoredBox(
                    color: Colors.black,
                    child: Stack(fit: StackFit.expand, children: [
                      LayoutBuilder(
                          builder: (_, constraints) => GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapUp: (tap) => _focus(
                                  tap.localPosition, constraints.biggest),
                              child: AndroidView(
                                  key: ValueKey(_cameraGeneration),
                                  viewType: 'gains_and_guide/food_camera',
                                  onPlatformViewCreated: _created))),
                      if (_barcode)
                        IgnorePointer(
                            child: Center(
                                child: FractionallySizedBox(
                                    widthFactor: .85,
                                    heightFactor: .32,
                                    child: DecoratedBox(
                                        decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                                color: Colors.white,
                                                width: 2)))))),
                      if (_photo case final photo?)
                        ColoredBox(
                            color: Colors.black,
                            child: InteractiveViewer(
                              maxScale: 5,
                              child: Image.memory(photo,
                                  fit: BoxFit.contain,
                                  semanticLabel: '촬영한 영양표'),
                            ))
                      else if (!_shooting)
                        Positioned(
                            left: 10,
                            right: 10,
                            bottom: 10,
                            child: Center(
                                child: DecoratedBox(
                                    decoration: BoxDecoration(
                                        color:
                                            Colors.black.withValues(alpha: .68),
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                    child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 7),
                                        child: Text(hint,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 14)))))),
                    ]))),
          Expanded(
              flex: 5,
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                  children: [
                    if (_barcode)
                      BarcodePanel(
                          macro: _macro,
                          onMacro: _ready ? _setMacro : null,
                          code: _code,
                          product: _product,
                          issue: _productIssue,
                          hint: _productHint,
                          choices: _choices,
                          onlineMissing: _onlineMissing,
                          showCandidates: () => setState(() {
                                _savedProduct = _product;
                                _product = null;
                              }),
                          restoreSaved: _savedProduct == null
                              ? null
                              : () => setState(() {
                                    _product = _savedProduct;
                                    _savedProduct = null;
                                    if (_choices.isNotEmpty) {
                                      _productHint = null;
                                      _productIssue = ProductIssue.ambiguous;
                                    }
                                  }),
                          selectChoice: (candidate) => setState(() {
                                _productHint = candidate;
                                _productIssue = candidate == null
                                    ? ProductIssue.ambiguous
                                    : ProductIssue.incomplete;
                              }),
                          reviewReference: _reviewReference,
                          busy: _looking || _finishing,
                          offline: _offline,
                          camera: _allowed == true && _error == null,
                          lookup: _lookupCode,
                          retry: () => _lookupCode(_code!, refresh: true),
                          reset: () => _change(false, barcode: true),
                          use: () => _finish(_product!),
                          edit: _review,
                          shoot: () => _change(true, link: true))
                    else if (_allowed == null)
                      const LinearProgressIndicator()
                    else if (!_allowed! || _error != null) ...[
                      Icon(Icons.no_photography_outlined,
                          size: 38, color: theme.colorScheme.primary),
                      const SizedBox(height: 12),
                      Text(_allowed == false
                          ? '카메라 권한이 필요해요. 권한 창이 뜨지 않으면 앱 설정에서 카메라를 허용해 주세요.'
                          : _error == 'search'
                              ? '식품 DB를 열지 못했어요.'
                              : _error == 'food'
                                  ? '음식 인식 모델을 열지 못했어요. 영양표로 전환해 보세요.'
                                  : '카메라 또는 문자 인식을 시작하지 못했어요.'),
                      TextButton(
                          onPressed: () {
                            setState(() {
                              _error = null;
                              _allowed = null;
                              _view = null;
                            });
                            _request();
                          },
                          child: const Text('다시 시도')),
                    ] else if (_label) ...[
                      LabelPhotoControls(
                        macro: _macro,
                        onMacro: _setMacro,
                        ready: _ready,
                        busy: _shooting,
                        curved: _curved,
                        failed: _failed,
                        onCurve: (value) => setState(() => _curved = value),
                        onShoot: _shoot,
                        onReview: _review,
                        onMacros: _manualMacros,
                      ),
                    ] else ...[
                      if (_pinned)
                        TextButton.icon(
                          onPressed: () => _change(false),
                          icon: const Icon(Icons.center_focus_strong),
                          label: const Text('다시 인식'),
                        )
                      else
                        OutlinedButton.icon(
                          onPressed: _chooseFood,
                          icon: const Icon(Icons.search),
                          label:
                              Text('인식 가능한 음식 ${_catalog.queries.length}종 보기'),
                        ),
                      if (_names.isEmpty) ...[
                        const SizedBox(height: 8),
                        const Text('예시 · 김밥, 비빔밥, 닭가슴살, 삶은 달걀'),
                        const Text('영양표를 찍으면 탄단지 비율이 비슷한 음식을 찾아요.'),
                      ] else ...[
                        Wrap(spacing: 6, children: [
                          for (final name in _names)
                            ChoiceChip(
                                label: Text(name),
                                selected: _name == name,
                                onSelected: (_) => _pin(name))
                        ]),
                        const Text('식약처 DB 추정치예요. 음식과 먹은 양을 확인해 주세요.'),
                        if (_matches.isEmpty)
                          Text(_cache.containsKey(_name)
                              ? '일치하는 식품이 없어요.'
                              : '영양정보를 찾고 있어요.'),
                        for (final food in _matches)
                          _FoodMatch(
                              food: food,
                              onTap: () => Navigator.pop(context, food)),
                      ],
                    ],
                    if (recent.isNotEmpty)
                      ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const Text('최근 확인한 영양표'),
                          children: [
                            for (final food in recent)
                              _FoodMatch(
                                  food: food,
                                  onTap: () {
                                    if (_code == null) {
                                      Navigator.pop(context, food);
                                    }
                                  })
                          ]),
                    if (_label && (_allowed == false || _error != null))
                      OutlinedButton.icon(
                          onPressed: _manualMacros,
                          icon: const Icon(Icons.tune),
                          label: const Text('탄단지로 찾기')),
                    if (!_barcode &&
                        (!_label || _allowed != true || _error != null))
                      OutlinedButton.icon(
                          onPressed: _review,
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('성분 직접 입력')),
                  ]))
        ])));
  }
}

class CameraFoodPicker extends StatefulWidget {
  const CameraFoodPicker({super.key, required this.names});
  final List<String> names;

  @override
  State<CameraFoodPicker> createState() => _CameraFoodPickerState();
}

class _CameraFoodPickerState extends State<CameraFoodPicker> {
  String keyText = '';

  @override
  Widget build(BuildContext context) {
    final names = widget.names
        .where((n) => normalizeFoodSearch(n).contains(keyText))
        .toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(
          18, 14, 18, MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: FractionallySizedBox(
          heightFactor: .82,
          child: Column(children: [
            Row(children: [
              Expanded(
                  child: Text('인식 가능한 음식 ${widget.names.length}종',
                      style: Theme.of(context).textTheme.titleMedium)),
              const CloseButton(),
            ]),
            const SizedBox(height: 8),
            TextField(
              onChanged: (value) =>
                  setState(() => keyText = normalizeFoodSearch(value)),
              decoration: const InputDecoration(
                  hintText: '음식 이름 검색', prefixIcon: Icon(Icons.search)),
            ),
            Expanded(
                child: names.isEmpty
                    ? const Center(
                        child: Text('목록에 없어요. 영양표를 촬영하거나 직접 입력해 주세요.'))
                    : ListView.builder(
                        itemCount: names.length,
                        itemBuilder: (_, i) => ListTile(
                              title: Text(names[i]),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.pop(context, names[i]),
                            ))),
          ]),
        ),
      ),
    );
  }
}

class LabelPhotoControls extends StatelessWidget {
  const LabelPhotoControls({
    super.key,
    this.macro,
    this.onMacro,
    required this.ready,
    required this.busy,
    required this.curved,
    required this.failed,
    required this.onCurve,
    required this.onShoot,
    required this.onReview,
    required this.onMacros,
  });
  final bool? macro;
  final ValueChanged<bool>? onMacro;
  final bool ready, busy, curved, failed;
  final ValueChanged<bool> onCurve;
  final VoidCallback onShoot, onReview, onMacros;

  @override
  Widget build(BuildContext context) {
    if (busy) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const LinearProgressIndicator(),
        const SizedBox(height: 14),
        const Text('탄수화물·단백질·지방을 읽고 있어요…'),
        TextButton(onPressed: onMacros, child: const Text('기다리지 않고 직접 입력')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (failed) const Text('사진을 읽지 못했어요. 초점을 맞추고 다시 찍어 주세요.'),
      FilledButton.icon(
        onPressed: ready ? onShoot : null,
        icon: const Icon(Icons.camera_alt_outlined),
        label: Text(ready ? '영양표 촬영' : '카메라 준비 중…'),
      ),
      TextButton.icon(
          onPressed: onMacros,
          icon: const Icon(Icons.tune),
          label: const Text('탄단지로 찾기')),
      if (macro != null)
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: macro!,
          onChanged: ready ? onMacro : null,
          title: const Text('접사'),
          secondary: const Icon(Icons.local_florist_outlined),
        ),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.local_drink_outlined),
        value: curved,
        onChanged: onCurve,
        title: const Text('병·캔 곡면 보정'),
        subtitle: curved ? const Text('정면에서 찍어 주세요.') : null,
      ),
      TextButton.icon(
          onPressed: onReview,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('성분 직접 입력')),
    ]);
  }
}

class _FoodMatch extends StatelessWidget {
  const _FoodMatch({required this.food, required this.onTap});
  final FoodReference food;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final q = food.serving?.quantity ?? food.basisQuantity;
    final amounts = <String>[];
    for (final item in macroLabels.entries) {
      final v = food.nutrientAmountFor(item.key, q);
      if (v != null) amounts.add('${item.value} ${formatGrams(v)}g');
    }
    return ListTile(
        contentPadding: EdgeInsets.zero,
        onTap: onTap,
        title: Text(food.name.replaceAll('_', ' · ')),
        subtitle: Text([
          if (food.manufacturer?.trim().isNotEmpty ?? false)
            food.manufacturer!.trim(),
          '${formatNutrientNumber(q)} ${food.unit} · ${food.caloriesFor(q)} kcal',
          if (amounts.isNotEmpty) amounts.join(' · ')
        ].join('\n')),
        trailing: const Icon(Icons.chevron_right));
  }
}
