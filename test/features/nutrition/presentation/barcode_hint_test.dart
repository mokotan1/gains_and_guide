import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/barcode_products.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/nutrition/presentation/food_scan_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const code = '8801007001647';
const reference = {
  'basis': 200,
  'unit': 'ml',
  'kcal': 105.5,
  'nutrients': {'c': 15, 'p': 6.5, 'f': 0},
  'year': 2023,
  'match': 'name',
};
const hint = {
  'code': code,
  'name': '고소한 검은콩 두유',
  'manufacturer': '바른식품',
  'category': '가공두유',
  'retired': true,
  'reference': reference,
};

class _RecentLabels extends Fake implements NutritionRepository {
  @override
  Future<List<FoodReference>> recentLabels(String userId) async => const [
        FoodReference(
            id: 'label:other',
            name: '다른 제품 영양표',
            unit: 'g',
            source: FoodReference.labelSource,
            basisQuantity: 100,
            basisCalories: 80),
      ];
}

BarcodeProducts service(Map data,
        {String status = 'incomplete', String? reason, List? candidates}) =>
    BarcodeProducts(MockClient((req) async {
      expect(req.url.queryParameters['code'], code);
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'status': status,
            'reason': reason,
            'candidates': candidates,
            'item': null,
            'hint': data,
          })),
          200);
    }), 'https://example.test', 'key', 'test');

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> openLookup(WidgetTester tester, BarcodeProducts products,
    {String input = code, bool camera = false}) async {
  const channel = MethodChannel('gains_and_guide/food_camera');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async => camera);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  if (camera) {
    messenger.setMockMethodCallHandler(SystemChannels.platform_views,
        (call) async {
      if (call.method == 'create') {
        final scan =
            MethodChannel('gains_and_guide/scan/${call.arguments['id']}');
        messenger.setMockMethodCallHandler(scan, (call) async => null);
        addTearDown(() => messenger.setMockMethodCallHandler(scan, null));
        return 1;
      }
      if (call.method == 'resize') return call.arguments;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
        SystemChannels.platform_views, null));
  }
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        barcodeProductsProvider.overrideWithValue(products),
        if (camera)
          nutritionRepositoryProvider.overrideWithValue(_RecentLabels()),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: Builder(
                  builder: (context) => TextButton(
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<FoodReference>(
                              builder: (_) => const FoodScanScreen())),
                      child: const Text('시작')))))));
  await tester.pumpAndSettle();
  await tap(tester, find.text('시작'));
  await tap(tester, find.text('바코드'));
  await tester.enterText(find.byType(TextField), input);
  await tap(tester, find.byTooltip('제품 조회'));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('바코드에 영양표를 연결할 때만 다른 제품의 최근 영양표를 숨긴다', (tester) async {
    await openLookup(tester, service({}, status: 'not_found'), camera: true);
    await tap(tester, find.text('영양표 촬영해서 연결'));
    expect(find.text('바코드 $code 에 연결'), findsOneWidget);
    expect(find.text('최근 확인한 영양표'), findsNothing);
    await tap(tester, find.text('바코드'));
    expect(find.text('최근 확인한 영양표'), findsOneWidget);
    await tap(tester, find.text('영양표'));
    await tap(tester, find.text('최근 확인한 영양표'));
    await tap(tester, find.text('다른 제품 영양표'));
    expect(find.text('시작'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  testWidgets('너무 긴 번호나 다른 문자를 잘라서 엉뚱한 제품을 조회하지 않는다', (tester) async {
    var requests = 0;
    final products = BarcodeProducts(MockClient((req) async {
      requests++;
      return http.Response('{"item":null,"status":"not_found"}', 200);
    }), 'https://example.test', 'key', 'test');
    await openLookup(tester, products, input: '0${code}1');
    expect(requests, 0);
    expect(find.text('번호를 다시 확인해 주세요.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'A$code');
    await tap(tester, find.byTooltip('제품 조회'));
    expect(requests, 0);
    await tester.enterText(find.byType(TextField), ' 8801 0070-01647 ');
    await tap(tester, find.byTooltip('제품 조회'));
    expect(requests, 1);
    expect(find.text(code), findsOneWidget);
    await tap(tester, find.text('다른 바코드 찾기'));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
  });

  testWidgets('온라인에 등록되지 않아도 기기 제품을 표시하고 결과를 안내한다', (tester) async {
    final products = service({}, status: 'not_found');
    await products.remember(
        code,
        const FoodReference(
          id: 'label:test',
          name: '저장한 두유',
          unit: 'ml',
          source: FoodReference.labelSource,
          basisQuantity: 100,
          basisCalories: 55,
        ));
    await openLookup(tester, products);
    await tap(tester, find.text('온라인으로 다시 조회'));
    expect(find.text('저장한 두유'), findsOneWidget);
    expect(find.textContaining('온라인에 등록된 제품이 없어'), findsOneWidget);
    expect(find.text('먹은 양 입력'), findsOneWidget);
  });

  testWidgets('제품명 차이는 중복 경고 대신 포장 확인을 요청한다', (tester) async {
    await openLookup(
        tester,
        service({
          ...hint,
          'retired': false,
          'reference': {...reference, 'match': 'report'},
        }, reason: 'name_mismatch'));
    expect(find.textContaining('제품명 표기가 달라요'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, '영양표 확인·수정'))
            .onPressed,
        isNull);
  });

  testWidgets('후보 재선택 시 포장 확인이 초기화되고 저장되지 않는다', (tester) async {
    final first = {
      ...hint,
      'retired': false,
      'reference': {...reference, 'match': 'report'},
    };
    final other = {...first, 'name': '테스트 두유 다른 제품'};
    await openLookup(
        tester,
        service({},
            status: 'ambiguous',
            reason: 'multiple',
            candidates: [first, other]));
    expect(find.byType(Checkbox), findsNothing);
    await tap(tester, find.text(first['name'] as String));
    await tap(tester, find.byType(Checkbox));
    await tap(tester, find.text('다른 후보 보기'));
    await tap(tester, find.text('테스트 두유 다른 제품'));
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    expect(tester.takeException(), isNull);
    expect(
        ProductChoices.parse([
          first,
          {...other, 'code': '123'}
        ], code),
        isNull);
    expect(ProductChoices.parse([first], code), isNull);
  });

  test('후보는 미등록도 정식 제품도 아니며 요청한 번호만 허용한다', () async {
    await expectLater(
        service(hint).find(code, scanned: true),
        throwsA(isA<IncompleteProduct>()
            .having((h) => h.reference?.year, 'year', 2023)));
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    for (final patch in [
      {'code': '0$code'},
      {'name': ' '},
      {'retired': 1}
    ]) {
      await expectLater(service({...hint, ...patch}).find(code),
          throwsA(ProductIssue.incomplete));
    }
    await expectLater(service(hint, status: 'ambiguous').find(code),
        throwsA(ProductIssue.ambiguous));
    expect(await service(hint, status: 'not_found').find(code), isNull);
  });

  test('불완전한 참고값을 버리고 실제 0과 매칭 근거는 유지한다', () {
    for (final patch in [
      {
        'nutrients': {'c': 1, 'p': 2}
      },
      {'unit': '회'},
      {'basis': 0},
      {'kcal': -1},
      {'basis': 1, 'kcal': 100},
      {'basis': 10001},
      {'year': '2020'},
      {'match': 'guess'},
      {'basis': double.infinity},
    ]) {
      final parsed = IncompleteProduct.parse({
        ...hint,
        'reference': {...reference, ...patch}
      }, code);
      expect(parsed?.name, hint['name']);
      expect(parsed?.reference, isNull);
    }
    final parsed =
        BarcodeReference.parse({...reference, 'match': 'report', 'kcal': 0})!;
    expect(parsed.kcal, 0);
    expect(parsed.byReport, isTrue);
    expect(parsed.macros[NutrientId.fat], 0);
  });

  testWidgets('포장 확인 전 편집 잠금, 취소 시 미저장, 수정한 값만 라벨로 저장', (tester) async {
    final products = service(hint);
    await openLookup(tester, products);
    expect(find.textContaining('생산 종료'), findsOneWidget);
    expect(find.textContaining('이름 기준 추정'), findsOneWidget);
    expect(find.text('먹은 양 입력'), findsNothing);
    expect(find.text('미등록 제품이에요'), findsNothing);
    final review = find.widgetWithText(FilledButton, '영양표 확인·수정');
    expect(tester.widget<FilledButton>(review).onPressed, isNull);
    await tap(tester, find.byType(Checkbox));
    await tap(tester, review);
    expect(find.text('105.5'), findsOneWidget);
    expect(find.text('6.5'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('유사 식품으로 빈칸 채우기'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    await tap(tester, review);
    await tester.enterText(find.byType(TextFormField).at(2), '110');
    await tap(tester, find.text('영양표 확인 후 저장'));
    final saved = (await products.find(code))!;
    expect(saved.source, FoodReference.labelSource);
    expect(saved.manufacturer, '바른식품');
    expect(saved.basisQuantity, 200);
    expect(saved.unit, 'ml');
    expect(saved.basisCalories, 110);
    expect(saved.nutrients.perBasis[NutrientId.fat], 0);
    expect(saved.nutrients.perBasis[NutrientId.sugar], isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('참고값 없는 후보는 직접 입력할 때 제품명만 가져온다', (tester) async {
    await openLookup(
        tester, service({...hint, 'reference': null, 'retired': false}));
    expect(find.textContaining('생산 종료'), findsNothing);
    expect(find.text('영양표 확인·수정'), findsNothing);
    await tap(tester, find.text('성분 직접 입력'));
    expect(find.text(hint['name'] as String), findsOneWidget);
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText).at(2))
            .controller
            .text,
        isEmpty);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  testWidgets('새 조회에서는 이전 확인을 지우고 직접 입력에 참고값을 넣지 않는다', (tester) async {
    await openLookup(
        tester,
        service({
          ...hint,
          'reference': {...reference, 'match': 'report'}
        }));
    expect(find.text('보고번호 일치'), findsOneWidget);
    await tap(tester, find.byType(Checkbox));
    await tap(tester, find.text('다른 바코드 찾기'));
    await tester.enterText(find.byType(TextField), code);
    await tap(tester, find.byTooltip('제품 조회'));
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    await tap(tester, find.text('성분 직접 입력'));
    expect(find.text('105.5'), findsNothing);
    expect(find.text('6.5'), findsNothing);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  testWidgets('기존 저장 제품은 온라인 재조회에 후보만 있어도 유지된다', (tester) async {
    final products = service(hint);
    await products.remember(
        code,
        const FoodReference(
            id: 'label:1',
            name: '저장한 두유',
            unit: 'g',
            source: FoodReference.labelSource,
            basisQuantity: 100,
            basisCalories: 50,
            nutrients: FoodNutrients({})));
    await openLookup(tester, products);
    await tap(tester, find.text('온라인으로 다시 조회'));
    expect(find.text('저장한 두유'), findsOneWidget);
    expect(find.text('먹은 양 입력'), findsOneWidget);
    expect(find.text('영양표 확인·수정'), findsNothing);
    await tap(tester, find.text('조회한 후보 보기'));
    expect(find.text('영양표 확인·수정'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    expect((await products.find(code))!.name, '저장한 두유');
    await tap(tester, find.text('저장한 제품으로 돌아가기'));
    expect(find.text('저장한 두유'), findsOneWidget);
    expect(find.text('먹은 양 입력'), findsOneWidget);
  });
}
