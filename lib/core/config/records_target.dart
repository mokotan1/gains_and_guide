import 'package:flutter/foundation.dart';

// A debug build must never fall back to the personal account when offline.
const _target = String.fromEnvironment('RECORDS_TARGET',
    defaultValue: kReleaseMode ? 'personal' : 'local');
const localRecordsMode = _target != 'personal';
const recordsDatabaseName =
    localRecordsMode ? 'gains_local_test.db' : 'gains_v5.db';
const recordsUrl = localRecordsMode
    ? 'http://127.0.0.1:55321'
    : 'https://ckueipwreznrmwiuuegk.supabase.co';
const recordsKey = localRecordsMode
    ? 'local-records-only'
    : 'sb_publishable_wjhbAN36exZuDnLA_fRY9w_axFSj08o';
