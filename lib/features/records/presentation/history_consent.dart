import 'package:flutter/material.dart';

/// Only a true result authorizes a change to the current sync settings.
Future<bool?> confirmHistorySync(
  BuildContext context,
  String account, {
  required bool alreadyEnabled,
}) {
  var consent = false;
  return showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.all(16),
        title: const Text('전체 기록 자동 연동'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(account, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            const Text(
              '한 번 켜면 앱을 사용할 때마다 이 기기의 기존 기록과 새 기록을 위 웹 계정으로 자동 전송합니다. '
              '직접 가져온 기록도 포함됩니다.',
            ),
            const SizedBox(height: 12),
            const Text(
              '완료한 근력 운동, 식사, 섭취 목표, 신체 측정, 하루 활동, 유산소 운동 요약을 보냅니다. '
              'GPS 좌표와 삭제 내역은 보내지 않습니다.',
            ),
            const SizedBox(height: 12),
            const Text(
              '처음 연동할 때 충돌하는 기록은 덮어쓰지 않습니다. '
              '앱에 로그인 상태를 저장하며 이 화면에서 언제든 연동을 끌 수 있습니다.',
            ),
            if (alreadyEnabled) ...[
              const SizedBox(height: 8),
              const Text('취소하면 기존 연동 설정을 유지합니다.'),
            ],
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: consent,
              onChanged: (value) => setState(() => consent = value == true),
              title: const Text('본인 계정과 기록을 확인했으며 건강 정보 자동 전송 및 저장에 동의합니다.'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: consent ? () => Navigator.pop(context, true) : null,
            child: const Text('자동 연동 켜기'),
          ),
        ],
      ),
    ),
  );
}
