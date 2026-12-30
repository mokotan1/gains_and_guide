import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/records/data/records_oauth.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/activity_transfer.dart';
import '../data/cardio_transfer.dart';
import '../data/manual_history.dart';
import '../data/records_api.dart' show Transfer;
import '../data/strength_history.dart';
import '../data/goal_history.dart';
import '../data/meal_history.dart';

typedef BodyEntry = ({String date, Map<String, Object> data});

Future<List<BodyEntry>> readBodyEntries(
    DatabaseExecutor db, String owner) async {
  if (owner.trim().isEmpty) throw const FormatException();
  final rows = await db.query('body_composition_measurements',
      columns: const [
        'date',
        'weight_kg',
        'muscle_kg',
        'kind',
        'value',
        'height_cm',
        'age_years',
        'equation_sex',
      ],
      where: 'user_id = ?',
      whereArgs: [owner],
      orderBy: 'date ASC');
  final entries = <BodyEntry>[];
  for (final row in rows) {
    final date = row['date'] as String;
    validateNutritionDate(date);
    final kind = BodyCompositionKind.values.asNameMap()[row['kind']];
    if (kind == null && row['kind'] != null) throw const FormatException();
    final m = BodyCompositionMeasurement(
      date: date,
      kind: kind,
      weightKg: (row['weight_kg'] as num?)?.toDouble(),
      muscleKg: (row['muscle_kg'] as num?)?.toDouble(),
      value: (row['value'] as num?)?.toDouble(),
      heightCm: (row['height_cm'] as num?)?.toDouble(),
      ageYears: row['age_years'] as int?,
      equationSex:
          RestingEnergyEquationSex.values.asNameMap()[row['equation_sex']],
    );
    if (!m.isValid) throw const FormatException();
    if (kind == null && m.weightKg == null && m.muscleKg == null) continue;
    entries.add((
      date: date,
      data: <String, Object>{
        'kind': kind?.name ?? 'weightOnly',
        if (m.weightKg != null) 'weight': m.weightKg!,
        if (m.muscleKg != null) 'muscle': m.muscleKg!,
        if (m.value != null) 'value': m.value!,
        if (kind == BodyCompositionKind.heightWeight) ...{
          'height': m.heightCm!,
          'age': m.ageYears!,
          'sex': m.equationSex!.name,
        },
      }
    ));
  }
  return entries;
}

Future<({int saved, int skipped})> sendBodyEntries(
  List<BodyEntry> entries, {
  String kind = 'body',
  List<String>? cardioIds,
  required String accountId,
  required bool Function() current,
  required Future<dynamic> Function(Map<String, dynamic>) save,
}) async {
  int saved = 0, skipped = 0;
  if (!{'body', 'activity', 'cardio'}.contains(kind) ||
      (kind == 'cardio' && cardioIds?.length != entries.length)) {
    throw const FormatException();
  }
  for (final (index, entry) in entries.indexed) {
    if (!current()) throw StateError('계정이 바뀌었어요.');
    try {
      final response = await save({
        'p_input': {
          'account_id': accountId,
          'consent': true,
          'kind': kind,
          'id': kind == 'cardio' ? cardioIds![index] : entry.date,
          'date': entry.date,
          'data': entry.data,
          'expected_version': 0,
        },
      });
      if (response is! Map || response['version'] != 1) {
        throw const FormatException();
      }
      saved++;
    } on PostgrestException catch (error) {
      if (error.code != 'PT409') rethrow;
      skipped++;
    }
  }
  return (saved: saved, skipped: skipped);
}

Future<bool?> confirmBodyTransfer(
        BuildContext context, String account, List<BodyEntry> entries,
        {String kind = 'body'}) =>
    confirmHistory(
        context, account, entries.map((entry) => entry.date).toList(), kind);

Future<bool?> confirmHistory(
    BuildContext context, String account, List<String> dates, String kind) {
  bool consent = false;
  return showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, change) => AlertDialog(
        title: Text('${_labels[kind]} 기록 보내기'),
        content: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$account 계정에 ${dates.length}건을 한 번만 보냅니다.'),
                if (kind != 'goal') Text('${dates.first} ~ ${dates.last}'),
                const SizedBox(height: 12),
                Text(switch (kind) {
                  'food' => '전체 기간의 식사 날짜, 끼니, 식품명, 섭취량과 영양 정보를 저장합니다.',
                  'goal' => '현재의 섭취 목표 방식과 열량 설정, 활동 계수를 저장합니다.',
                  'workout' =>
                    '전체 기간의 완료한 근력 운동을 보냅니다. 운동 날짜와 시작 시각, 종목, 세트별 중량과 횟수를 저장합니다.',
                  'activity' =>
                    '걸음 수, 활동 열량, 공복 체중, 수면, 수분·카페인·알코올 섭취, 피로와 근육통을 날짜별로 저장합니다.',
                  'cardio' =>
                    '운동명, 날짜, 코스명, 시간, 거리, 강도와 평균 심박을 저장합니다. GPS 좌표는 제외합니다.',
                  _ =>
                    '측정일과 체중, 골격근량, 체지방률, 제지방량, 기초대사량 또는 계산에 사용한 키·나이·성별을 저장합니다.',
                }),
                const Text(
                    '계정에 이미 있는 기록은 유지합니다. 웹 프로필의 내 데이터에서 전송한 기록을 삭제할 수 있습니다.'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: consent,
                  onChanged: (value) => change(() => consent = value == true),
                  title: const Text('본인 기록과 계정임을 확인했고 전송에 동의합니다.'),
                ),
              ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: consent ? () => Navigator.pop(context, true) : null,
              child: const Text('보내기')),
        ],
      ),
    ),
  );
}

const _labels = {
  'workout': '근력 운동',
  'food': '식단',
  'goal': '섭취 목표',
  'body': '신체 측정',
  'activity': '하루 활동',
  'cardio': '유산소'
};

final _historyReaders =
    <String, Future<List<Transfer>> Function(DatabaseHelper, String)>{
  'workout': strengthHistory,
  'goal': goalHistory,
  'food': mealHistory,
};

class BodyTransfer extends ConsumerStatefulWidget {
  const BodyTransfer({super.key, required this.owner, required this.api});
  final String owner;
  final SupabaseClient api;

  @override
  ConsumerState<BodyTransfer> createState() => _BodyTransferState();
}

class _BodyTransferState extends ConsumerState<BodyTransfer> {
  bool busy = false;
  String note = '';
  String? account;

  Future<void> transfer(String kind) async {
    final api = widget.api;
    final owner = widget.owner;
    final user = api.auth.currentUser;
    if (busy || user == null) return;
    bool current() =>
        mounted &&
        widget.api == api &&
        widget.owner == owner &&
        ref.read(userIdentityProvider).userId == owner &&
        api.auth.currentUser?.id == user.id;
    if (!current()) return;
    setState(() {
      busy = true;
      account = user.id;
      note = '기기에 저장된 ${_labels[kind]} 기록을 확인하고 있어요.';
    });
    try {
      final reader = _historyReaders[kind];
      if (reader != null) {
        final items = await reader(DatabaseHelper.instance, owner);
        if (!mounted || !current()) return;
        if (items.isEmpty) {
          note = '기기에 보낼 수 있는 ${_labels[kind]} 기록이 없어요.';
          return;
        }
        final approved = await confirmHistory(
            context,
            recordsAccountLabel(user),
            [for (final item in items) item['date'] as String],
            kind);
        if (!current() || approved != true) {
          note = '';
          return;
        }
        final result = await sendHistory(
            entries: items,
            kind: kind,
            api: api,
            uid: user.id,
            current: current,
            progress: (totals) {
              final count = totals.saved + totals.skipped + totals.invalid;
              setState(() =>
                  note = '${_labels[kind]} 전송 중 · $count/${items.length}건');
            });
        if (current()) {
          note =
              '${_labels[kind]} 전송 ${result.saved}건 · 기존 또는 삭제된 기록 ${result.skipped}건 건너뜀'
              '${result.invalid > 0 ? ' · 형식 확인 필요 ${result.invalid}건' : ''}';
        }
        return;
      }
      final db = await DatabaseHelper.instance.database;
      if (!current()) return;
      final cardio = kind == 'cardio'
          ? await readCardioEntries(db, owner)
          : <CardioEntry>[];
      final entries = switch (kind) {
        'activity' => await readActivityEntries(db, owner),
        'cardio' => [for (final e in cardio) (date: e.date, data: e.data)],
        _ => await readBodyEntries(db, owner),
      };
      if (!mounted || !current()) return;
      if (entries.isEmpty) {
        note = '기기에 보낼 ${_labels[kind]} 기록이 없어요.';
        return;
      }
      final approved = await confirmBodyTransfer(
          context, recordsAccountLabel(user), entries,
          kind: kind);
      if (approved != true || !current()) {
        note = '';
        return;
      }
      final result = await sendBodyEntries(entries,
          kind: kind,
          cardioIds: [for (final e in cardio) e.id],
          accountId: user.id,
          current: current,
          save: (params) => api
              .rpc('save_health_record_v1', params: params)
              .timeout(const Duration(seconds: 20)));
      if (current()) {
        note =
            '${_labels[kind]} 전송 ${result.saved}건 · 기존 또는 삭제된 기록 ${result.skipped}건 건너뜀';
      }
    } catch (_) {
      if (current()) note = '전송을 마치지 못했어요. 다시 시도하면 이미 저장된 기록은 건너뜁니다.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          if (!current()) note = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final kind in _labels.keys)
            Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: OutlinedButton.icon(
                  onPressed: busy || widget.api.auth.currentUser == null
                      ? null
                      : () => transfer(kind),
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: Text('${_labels[kind]} 기록 보내기'),
                )),
          if (busy) const LinearProgressIndicator(),
          if (note.isNotEmpty && account == widget.api.auth.currentUser?.id)
            Text(note),
        ],
      );
}
