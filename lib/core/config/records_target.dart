import 'package:flutter/foundation.dart';

import 'api_origin.dart';

// A debug build must never fall back to the personal account when offline.
const _target = String.fromEnvironment('RECORDS_TARGET',
    defaultValue: kReleaseMode ? 'personal' : 'local');
const localRecordsMode = _target != 'personal';
const recordsDatabaseName =
    localRecordsMode ? 'gains_local_test.db' : 'gains_v5.db';
const _defaultRecordsUrl = localRecordsMode
    ? 'http://127.0.0.1:55321'
    : 'https://ckueipwreznrmwiuuegk.supabase.co';
final _workerRecordsOrigin = workerApiOrigin.isNotEmpty &&
        (!localRecordsMode ||
            isLoopbackApiHost(Uri.parse(workerApiOrigin).host))
    ? workerApiOrigin
    : '';
final recordsUrl =
    _workerRecordsOrigin.isEmpty ? _defaultRecordsUrl : _workerRecordsOrigin;
final recordsKey = _workerRecordsOrigin.isNotEmpty
    ? 'worker-client'
    : localRecordsMode
        ? 'local-records-only'
        : 'sb_publishable_wjhbAN36exZuDnLA_fRY9w_axFSj08o';
