import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/nutrition/data/mfds_food_catalog.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_scan.dart';
import 'package:gains_and_guide/features/nutrition/presentation/food_label_review.dart';
import 'package:gains_and_guide/features/nutrition/presentation/barcode_panel.dart';
import 'package:gains_and_guide/features/nutrition/presentation/food_scan_screen.dart';
import 'package:gains_and_guide/features/nutrition/presentation/food_entry_form_screen.dart';
import 'package:gains_and_guide/features/nutrition/presentation/macro_food_picker.dart';
import 'nutrition_widgets_test.dart' as fixtures;

const sample = '제품명: 시험빵\n총 내용량 200g\n열량 240 kcal\n단백질 12 g\n당류 0 g';
const scanned = FoodReference(
    id: 'label',
    name: '시험빵',
    unit: 'g',
    source: FoodReference.labelSource,
    basisQuantity: 200,
    basisCalories: 240,
    nutrients: FoodNutrients({NutrientId.protein: 12, NutrientId.sugar: 0}));
const match = FoodReference(
    id: 'a',
    name: '비슷한 빵',
    unit: 'g',
    source: 'db',
    basisQuantity: 100,
    basisCalories: 121,
    nutrients: FoodNutrients({
      NutrientId.protein: 6,
      NutrientId.sugar: .2,
      NutrientId.carbs: 15,
      NutrientId.sodium: 110
    }));

class _Catalog extends Fake implements MfdsFoodCatalog {
  @override
  Future<List<FoodReference>> similarTo(FoodReference label) async => [match];
}

final _bread = match.withNutrients(const FoodNutrients({
  NutrientId.carbs: 15,
  NutrientId.protein: 6,
  NutrientId.fat: 0,
}));

class _Matches extends Fake implements MfdsFoodCatalog {
  final requests = <Completer<List<FoodReference>>>[];
  @override
  Future<List<FoodReference>> matchMacros(MacroProfile target) {
    requests.add(Completer<List<FoodReference>>());
    return requests.last.future;
  }
}

void main() {
  test('열량과 탄단지 차이가 크면 수치를 바꾸지 않고 확인을 요청한다', () {
    final label = ScannedLabel.parse('40 kcal 탄수화물 98g 지방 0g 단백질 1g');
    expect(label.checkEnergy, isTrue);
    expect(label.values[NutrientId.carbs], 98);
    expect(ScannedLabel.parse('40 kcal 탄수화물 9g 지방 0g 단백질 1g').checkEnergy,
        isFalse);
    expect(ScannedLabel.parse('40 kcal 탄수화물 98g').checkEnergy, isFalse);
  });

  test('키보드가 섞인 OCR에서 98과 68의 끝자리를 g로 추측하지 않는다', () {
    const raw = '영양정보\n10mg9% 탄수화물98 3% 당류\n68 지방0g0% 트랜스템\n'
        '0mg 0% 단백 백질\n080% 콜레스테롤 요열량\n2000기준 backspace\nenter';
    final one = ScannedLabel.parse(raw);
    expect(one.values, {NutrientId.fat: 0});
    expect(one.kcal, isNull);
    final combined = LabelReading.fromPhoto([
      raw,
      '영양정보 총 내용량 250 ml\n탄수화물 9g 3% 당류 6g\n단백 백질 0g',
      '탄수화물 9 g 3% 당류 6 g\n나트륨 10mg'
    ]);
    expect(combined.label.values, {
      NutrientId.carbs: 9,
      NutrientId.sugar: 6,
      NutrientId.sodium: 10,
      NutrientId.protein: 0,
      NutrientId.fat: 0,
    });
  });

  test('기준량이 다르면 수치가 같아도 한 회분으로 합치지 않는다', () {
    for (final passes in [
      ['100g당 40 kcal 당류 5g', '200g당 40 kcal 당류 5g'],
      ['100g당 200g당 40 kcal 당류 5g']
    ]) {
      final label = LabelReading.fromPhoto(passes).label;
      expect(label.ambiguous, isTrue);
      expect(label.values, isEmpty);
      expect(label.kcal, isNull);
      expect(label.quantity, isNull);
    }
  });

  testWidgets('바코드 접사는 지원 카메라에서만 표시하고 직접 입력을 유지한다', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    bool? close;
    Future<void> show(bool? macro) async {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: ListView(padding: const EdgeInsets.all(18), children: [
            BarcodePanel(
                macro: macro,
                onMacro: (value) => close = value,
                code: null,
                product: null,
                busy: false,
                offline: false,
                camera: true,
                lookup: (_) {},
                retry: () {},
                reset: () {},
                use: () {},
                edit: () {},
                shoot: () {})
          ]))));
      await tester.pumpAndSettle();
    }

    await show(null);
    expect(find.text('접사'), findsNothing);
    await tester.enterText(find.byType(TextField), '8801');
    await show(false);
    await tester.tap(find.text('접사'));
    expect(close, isTrue);
    await show(true);
    expect(find.text('8801'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  final dishes = File('android/app/src/main/assets/food/dishes.txt')
      .readAsLinesSync()
      .map((line) {
    final fields = line.split('|');
    return [fields.first, fields.length == 3 ? fields.last : fields.first];
  }).toList();
  test('확장 음식 번호와 기존 사물 탐지 번호를 혼동하지 않고 검색어를 분리한다', () {
    final catalog = CameraFoodCatalog(dishes);
    expect(catalog.queries.length, 200);
    expect(catalog.queries['닭가슴살'], contains('닭고기가슴'));
    expect(catalog.queries['삶은 달걀'], '달걀삶은것');
    expect(
        catalog.candidates([
          {'id': 46},
          {'dish': 46},
          {'dish': -1},
          {'dish': 200},
          {'id': 99}
        ]),
        [dishes[46][0]]);
    expect(CameraFoodCatalog([]).queries.length, 0);
  });

  testWidgets('작은 화면에서도 음식을 찾아 선택할 수 있다', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? selected;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
          onPressed: () async {
            selected = await showModalBottomSheet<String>(
              context: context,
              isScrollControlled: true,
              builder: (_) => CameraFoodPicker(
                  names: CameraFoodCatalog(dishes).queries.keys.toList()
                    ..sort()),
            );
          },
          child: const Text('목록 열기')),
    ))));
    await tester.tap(find.text('목록 열기'));
    await tester.pumpAndSettle();
    expect(find.text('인식 가능한 음식 200종'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '없는음식항목');
    await tester.pumpAndSettle();
    expect(find.textContaining('목록에 없어요'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '삶은달걀');
    await tester.pumpAndSettle();
    await tester.tap(find.text('삶은 달걀'));
    await tester.pumpAndSettle();
    expect(selected, '삶은 달걀');
    expect(tester.takeException(), isNull);
  });

  testWidgets('접사 지원 여부와 촬영 중 상태, 직접 입력을 구분한다', (tester) async {
    bool? close;
    var action = '';
    Future<void> show({bool? macro, bool busy = false}) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ListView(children: [
        LabelPhotoControls(
            ready: true,
            busy: busy,
            curved: false,
            macro: macro,
            onMacro: (v) => close = v,
            failed: false,
            onCurve: (_) {},
            onShoot: () => action = 'shoot',
            onReview: () => action = 'review',
            onMacros: () => action = 'macros'),
      ]))));
      await tester.pump();
    }

    await show();
    expect(find.text('접사'), findsNothing);
    await show(macro: false);
    await tester.tap(find.text('접사'));
    expect(close, true);
    await tester.tap(find.text('성분 직접 입력'));
    expect(action, 'review');
    await tester.tap(find.text('탄단지로 찾기'));
    expect(action, 'macros');
    await tester.tap(find.text('영양표 촬영'));
    expect(action, 'shoot');
    await show(busy: true);
    expect(find.text('영양표 촬영'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text('기다리지 않고 직접 입력'));
    expect(action, 'macros');
  });

  test('제품 열량과 OCR로 잘린 기준치 각주를 구분한다', () {
    const raw = '영양정보 총 내용량 40 g\n175 kcal\n나트륨 240 mg 12%\n'
        '1일 영양성분 기준치에 대한 비율(%)은 20\n'
        '00 kcal 기준이므로 개인의 필요 열량에 따라 다를 수 있습니다.';
    final scan = ScannedLabel.parse(raw);
    expect((scan.kcal, scan.quantity, scan.unit), (175.0, 40.0, 'g'));
    expect(scan.ambiguous, isFalse);
    expect(scan.values[NutrientId.sodium], 240);
    final photo = LabelReading.fromPhoto([
      raw,
      '총내용량 40g\n175kcal\n단백질 8g\n'
          '1일 영양성분 기준치에 대한 비율은 2,00 kcal를 기준으로 합니다.'
    ]);
    expect(photo.label.kcal, 175);
    expect(photo.label.ambiguous, isFalse);
    expect(photo.label.values[NutrientId.protein], 8);
  });

  test('각주만 인식한 경우와 0 kcal 제품, 실제 복수 열량을 구분한다', () {
    expect(ScannedLabel.parse('00 kcal 기준이므로 개인의 필요 열량에 따라').kcal, isNull);
    expect(ScannedLabel.parse('영양정보 500 ml당 0 kcal\n2,000kcal를 기준으로').kcal, 0);
    expect(ScannedLabel.parse('영양정보 총내용량 2,000 kcal\n나트륨 30mg').kcal, 2000);
    final dual = ScannedLabel.parse('100g당 350kcal\n총 내용량 50g 175kcal\n'
        '1일 영양성분 기준치에 대한 비율은 00 kcal 기준이므로 개인의 필요 열량에 따라');
    expect(dual.kcal, isNull);
    expect(dual.ambiguous, isTrue);
  });

  testWidgets('상세 입력으로 넘어갈 때 제품 열량과 기준량은 유지한다', (tester) async {
    final reading = LabelReading.fromPhoto([
      '총 내용량 40g\n175 kcal\n탄수화물 15g\n'
          '00 kcal 기준이므로 개인의 필요 열량에 따라 다를 수 있습니다.'
    ], macrosOnly: true);
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            home:
                FoodLabelReview(text: reading.text, reading: reading.label))));
    expect(find.text('175'), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
  });
  test('영양표의 단위 표기와 비율, 표 구분선을 처리하고 다른 줄의 값은 붙이지 않는다', () {
    final v = ScannedLabel.parse('나트륨 (mg) 320 16%\n탄수화물 | 23 g 7%\n'
        '당류 12 ｇ 12%\n단백질 7 g 13%\n지방 5 g 9%\n포화지방 2,5g 17%\n'
        '콜레스테롤 15㎎ 5%\n칼슘\n80mg');
    expect(v.values, {
      NutrientId.sodium: 320,
      NutrientId.carbs: 23,
      NutrientId.sugar: 12,
      NutrientId.protein: 7,
      NutrientId.fat: 5,
      NutrientId.saturatedFat: 2.5,
      NutrientId.cholesterol: 15,
    });
  });
  test('한 장의 원본과 보정본에서 더 많은 수치를 읽은 결과를 고른다', () {
    final result = LabelReading.fromPhoto(['240 kcal', sample]);
    expect(result.text, sample);
    expect(result.label.values[NutrientId.sugar], 0);
    expect(result.label.values[NutrientId.protein], 12);
    expect(LabelReading.fromPhoto(['', '  ']).label.values, isEmpty);
    expect(LabelReading.fromPhoto(['135 kcal']).label.kcal, 135);
    final paired =
        LabelReading.fromPhoto(['135 kcal', '총 내용량 250ml 단백질 12g 지방 3g']);
    expect(paired.label.kcal, 135);
    expect(paired.label.quantity, 250);
    expect(paired.label.values[NutrientId.protein], 12);
  });

  test('같은 사진에서 다르게 읽힌 기준량과 영양 수치를 임의로 고르지 않는다', () {
    final result =
        LabelReading.fromPhoto([sample, '총내용량 100g 210kcal 단백질 17g']);
    expect(result.label.kcal, isNull);
    expect(result.label.quantity, isNull);
    expect(result.label.values[NutrientId.protein], isNull);
    expect(result.label.ambiguous, isTrue);
  });

  test('탄단지 전용 판독은 다른 성분과 열량 충돌의 영향을 받지 않는다', () {
    final reading = LabelReading.fromPhoto([
      '탄수화물 30g 단백질 12g 당류 8g 250kcal',
      '지방 0g 나트륨 500mg 당류 6g 200kcal',
    ], macrosOnly: true);
    expect(reading.label.values,
        {NutrientId.carbs: 30, NutrientId.protein: 12, NutrientId.fat: 0});
    expect(reading.label.kcal, isNull);
    expect(
        LabelReading.fromPhoto(['탄수화물 30g 지방 6g', '지방 4g'], macrosOnly: true)
            .label
            .values,
        {NutrientId.carbs: 30});
    expect(
        LabelReading.fromPhoto(['100g당 탄수화물 30g', '200g당 지방 4g'],
                macrosOnly: true)
            .label
            .values,
        isEmpty);
  });

  testWidgets('320px 촬영 결과에서 제품명·기준량·열량 없이 바로 후보를 선택한다', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final catalog = _Matches();
    FoodReference? selected;
    ScannedLabel? edited;
    var retaken = false;
    await tester.pumpWidget(ProviderScope(
        overrides: [mfdsFoodCatalogProvider.overrideWithValue(catalog)],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: MacroFoodPicker(
                label: LabelReading.fromPhoto(['탄수화물 30g 단백질 12g 지방 0g 당류 9g'],
                        macrosOnly: true)
                    .label,
                quality: 'glare',
                onSelect: (food) => selected = food,
                onReview: (label) => edited = label,
                onRetake: () => retaken = true))));
    expect(catalog.requests.length, 1);
    catalog.requests.first.complete([_bread]);
    await tester.pumpAndSettle();
    expect(find.textContaining('빛이 반사'), findsOneWidget);
    expect(find.text('당류'), findsNothing);
    expect(find.text('비슷한 빵'), findsOneWidget);
    await tester.tap(find.text('비슷한 빵'));
    expect(selected, same(_bread));
    await tester.enterText(find.byKey(const ValueKey(NutrientId.fat)), '2,5');
    await tester.pump();
    expect(find.text('비슷한 빵'), findsNothing);
    await tester.pump(const Duration(milliseconds: 350));
    expect(catalog.requests.length, 2);
    await tester.tap(find.text('영양표로 직접 기록하기'));
    expect(edited!.values[NutrientId.fat], 2.5);
    await tester.enterText(find.byKey(const ValueKey(NutrientId.protein)), '');
    await tester.pump();
    catalog.requests.last.complete([_bread]);
    await tester.pumpAndSettle();
    expect(find.text('비슷한 빵'), findsNothing);
    expect(find.textContaining('세 값을 입력'), findsOneWidget);
    await tester.tap(find.byTooltip('다시 촬영'));
    expect(retaken, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('직접 입력은 0과 빈값, DB 오류, 빈 목록을 구분한다', (tester) async {
    final catalog = _Matches();
    await tester.pumpWidget(ProviderScope(
        overrides: [mfdsFoodCatalogProvider.overrideWithValue(catalog)],
        child: MaterialApp(
            home: MacroFoodPicker(
                label: ScannedLabel.parse(''),
                quality: 'blur',
                onSelect: (_) {},
                onReview: (_) {},
                onRetake: () {}))));
    expect(find.textContaining('글자가 흐려'), findsOneWidget);
    for (final id in labelMacros) {
      await tester.enterText(find.byKey(ValueKey(id)), '0');
    }
    await tester.pumpAndSettle();
    expect(catalog.requests, isEmpty);
    expect(find.textContaining('모두 0g'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey(NutrientId.protein)), '15');
    await tester.pump(const Duration(milliseconds: 350));
    catalog.requests.single.completeError(Exception('unavailable'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다시 시도'));
    await tester.pump();
    catalog.requests.last.complete([]);
    await tester.pumpAndSettle();
    expect(find.textContaining('가까운 음식이 없어요'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('검색 결과가 없으면 검색어를 이어 받아 성분과 0을 기록한다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final memory = fixtures.MemoryNutrition();
    await tester.pumpWidget(fixtures.app(
        const FoodEntryFormScreen(date: '2026-12-15', meal: 'lunch'), memory,
        search: fixtures.SearchFoods(foods: const [])));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('food-search-query')), '새로운 간식');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('성분 입력 · 유사 식품 찾기'));
    await tester.pumpAndSettle();
    expect(find.text('새로운 간식'), findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(2), '280');
    await tester.enterText(fields.at(4), '10');
    await tester.enterText(fields.at(6), '0');
    await tester.ensureVisible(find.text('입력한 성분 그대로 사용'));
    await tester.tap(find.text('입력한 성분 그대로 사용'));
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('food-save-and-finish'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(memory.saved.single.food.name, '새로운 간식');
    expect(memory.saved.single.calories, 280);
    expect(memory.saved.single.food.nutrients.perBasis,
        {NutrientId.protein: 10, NutrientId.sugar: 0});
  });
  test('성분 뒤에 이어지는 당류를 기준량으로 읽지 않는다', () {
    final v = ScannedLabel.parse(sample);
    expect((v.quantity, v.unit), (200.0, 'g'));
    final milk = ScannedLabel.parse('총 내용량 200 ml\n탄수화물 19g 당류 13g');
    expect((milk.quantity, milk.unit), (200.0, 'ml'));
    expect(milk.values[NutrientId.sugar], 13);
  });
  test('영양표에서 100ml 기준과 총량, 소수, 0, mg, 일일 참고 열량을 구분한다', () {
    final v =
        ScannedLabel.parse('총 내용량 300 mL\n100 ml당 72 kcal\n나트륨 1,120 mg 56%\n'
            '단백질 1.5 g 지방 0g 포화지방 0g 탄수화물 12g 식이섬유 900mg 당류 0.5g 미만 '
            '1일 영양성분 기준치는 2,000kcal를 기준으로');
    expect((v.quantity, v.unit, v.kcal), (100.0, 'ml', 72.0));
    expect(v.values[NutrientId.sodium], 1120);
    expect(v.values[NutrientId.protein], 1.5);
    expect(v.values[NutrientId.fat], 0);
    expect(v.values[NutrientId.fiber], .9);
    expect(v.values.containsKey(NutrientId.sugar), false);
    expect(v.ambiguous, false);
  });
  test('서로 다른 열의 수치를 임의로 합치지 않는다', () {
    final v =
        ScannedLabel.parse('100g당 130 kcal 1회 260 kcal 단백질 3g 단백질 6g 포화지방 3g');
    expect(v.kcal, isNull);
    expect(v.values[NutrientId.protein], isNull);
    expect(v.values[NutrientId.fat], isNull);
    expect(v.ambiguous, isTrue);
  });
  test('유사식품은 표시된 0과 열량을 보존하고 빠진 성분만 기준량에 맞춰 추정한다', () {
    final food = supplementLabel(scanned, match);
    expect(food.basisCalories, 240);
    expect(food.nutrients.perBasis, scanned.nutrients.perBasis);
    expect(food.nutrients.estimates[NutrientId.sugar], isNull);
    final restored = FoodNutrients.fromJson(food.nutrients.toJson());
    expect(restored.estimates[NutrientId.carbs]?.value, 30);
    expect(restored.estimates[NutrientId.sodium]?.value, 220);
    expect(restored.estimates[NutrientId.sodium]?.source, '유사식품:비슷한 빵');
    expect(
        similarFoodScore(scanned,
            match.withNutrients(const FoodNutrients({NutrientId.protein: 50}))),
        isNull);
    expect(similarFoodScore(scanned.withNutrients(FoodNutrients.empty), match),
        isNull);
    expect(
        similarFoodScore(scanned,
            FoodReference.custom(name: 'test', calories: 240, protein: 12)),
        isNull);
  });

  for (final useSimilar in [false, true]) {
    testWidgets('320px 영양표 확인과 선택적 빈칸 채우기 $useSimilar', (tester) async {
      tester.view.physicalSize = const Size(320, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FoodReference? saved;
      await tester.pumpWidget(ProviderScope(
          overrides: [mfdsFoodCatalogProvider.overrideWithValue(_Catalog())],
          child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Builder(
                  builder: (context) => Scaffold(
                      body: TextButton(
                          onPressed: () async {
                            saved = await Navigator.push<FoodReference>(
                                context,
                                MaterialPageRoute(
                                    builder: (_) =>
                                        const FoodLabelReview(text: sample)));
                          },
                          child: const Text('open')))))));
      Future<void> tap(String text) async {
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await tap('open');
      expect(find.text('시험빵'), findsOneWidget);
      if (useSimilar) {
        await tap('유사 식품으로 빈칸 채우기');
        await tap('비슷한 빵 · 242 kcal');
      }
      await tap(useSimilar ? '추정값 포함해 사용' : '입력한 성분 그대로 사용');
      expect(saved!.nutrients.perBasis, scanned.nutrients.perBasis);
      expect(saved!.nutrients.hasEstimates, useSimilar);
      expect(saved!.serving?.quantity, 200);
      expect(saved!.caloriesFor(100), 120);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('카메라 없이도 영양표 탭에서 탄단지 입력 후 식약처 항목을 반환한다', (tester) async {
    const channel = MethodChannel('gains_and_guide/food_camera');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final catalog = _Matches();
    FoodReference? selected;
    await tester.pumpWidget(ProviderScope(
        overrides: [mfdsFoodCatalogProvider.overrideWithValue(catalog)],
        child: MaterialApp(
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () async {
                          selected = await Navigator.push<FoodReference>(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const FoodScanScreen()));
                        },
                        child: const Text('open')))))));
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await tap('open');
    await tap('영양표');
    await tap('탄단지로 찾기');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap('탄단지로 찾기');
    for (final id in labelMacros) {
      await tester.enterText(
          find.byKey(ValueKey(id)), _bread.nutrients.perBasis[id].toString());
    }
    await tester.pump(const Duration(milliseconds: 350));
    catalog.requests.single.complete([_bread]);
    await tester.pumpAndSettle();
    await tap('비슷한 빵');
    expect(selected, same(_bread));
    expect(tester.takeException(), isNull);
  });

  testWidgets('카메라 권한 없이도 성분 직접 입력 가능', (tester) async {
    const channel = MethodChannel('gains_and_guide/food_camera');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: FoodScanScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('성분 직접 입력'));
    await tester.pumpAndSettle();
    expect(find.text('제품과 기준량'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
