import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/database_helper.dart';
import 'app_logger.dart';
import 'snackbars.dart';

/// Outcome of a picker-driven import (B-03): cancel is NOT success.
enum BackupImportStatus { success, cancelled, error }

class BackupImportOutcome {
  final BackupImportStatus status;
  final String? errorMessage;
  const BackupImportOutcome(this.status, [this.errorMessage]);
  const BackupImportOutcome.success()
    : status = BackupImportStatus.success,
      errorMessage = null;
  const BackupImportOutcome.cancelled()
    : status = BackupImportStatus.cancelled,
      errorMessage = null;
  BackupImportOutcome.error(String m)
    : status = BackupImportStatus.error,
      errorMessage = m;
  bool get isSuccess => status == BackupImportStatus.success;
  bool get isCancelled => status == BackupImportStatus.cancelled;
}

class BackupService {
  static const _lastBackupKey = 'last_backup_at';
  static const _dismissedKey = 'backup_banner_dismissed_at';

  static String _stamp(DateTime now) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}';
  }

  static String buildBackupFileName(DateTime now, String extension) =>
      'talako_backup_${_stamp(now)}.${extension.replaceFirst('.', '')}';

  static Future<File> exportJsonBackup() async {
    final data = await DatabaseHelper.instance.exportBackup();
    if (data == null) throw Exception('No data to export');
    final jsonString = const JsonEncoder.withIndent('  ').convert(data);
    final dir = await getApplicationDocumentsDirectory();
    final file = File(
      '${dir.path}/${buildBackupFileName(DateTime.now(), 'json')}',
    );
    await file.writeAsString(jsonString);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastBackupKey, DateTime.now().toIso8601String());
    return file;
  }

  static Future<File> exportRawDb() async {
    final helper = DatabaseHelper.instance;
    final dir = await getApplicationDocumentsDirectory();
    final dest = File(
      '${dir.path}/${buildBackupFileName(DateTime.now(), 'db')}',
    );
    // A-04: sidecar-safe, checkpoint-verified single-file export.
    await helper.exportRawDbTo(dest.path);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastBackupKey, DateTime.now().toIso8601String());
    return dest;
  }

  static Future<void> importJsonFile(String path) async {
    final file = File(path);
    final jsonString = await file.readAsString();
    final data = jsonDecode(jsonString) as Map<String, dynamic>;
    await DatabaseHelper.instance.importBackup(data);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastBackupKey, DateTime.now().toIso8601String());
  }

  static Future<String?> _pickPath(Future<String?> Function()? override) async {
    // B-06: picker failures (OEM file managers, activity issues) are caught
    // by callers via the error outcome instead of crashing async.
    // file_picker 13: static FilePicker.pickFiles -> List<PlatformFile>.
    if (override != null) return override();
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return null;
    return files.first.path;
  }

  /// Picks a JSON/db backup and imports it, distinguishing cancel (B-03).
  static Future<BackupImportOutcome> pickAndImportJsonDetailed({
    Future<String?> Function()? pickerOverride,
  }) async {
    String? path;
    try {
      path = await _pickPath(pickerOverride);
    } catch (e, s) {
      logError('import-json-pick', e, s);
      return BackupImportOutcome.error(
        'The file picker failed. Please try again.',
      );
    }
    if (path == null) return const BackupImportOutcome.cancelled();
    try {
      if (path.toLowerCase().endsWith('.db')) {
        await DatabaseHelper.instance.restoreRawDatabase(path);
      } else {
        await importJsonFile(path);
      }
      return const BackupImportOutcome.success();
    } catch (e, s) {
      logError('import-json', e, s);
      return BackupImportOutcome.error(
        userErrorMessage(e, fallback: 'Import failed. Please try again.'),
      );
    }
  }

  /// Legacy wrapper: error message, or null for success AND cancel.
  /// Prefer [pickAndImportJsonDetailed] so cancel never reads as success.
  static Future<String?> pickAndImportJson() async {
    final outcome = await pickAndImportJsonDetailed();
    return outcome.errorMessage;
  }

  static Future<BackupImportOutcome> pickAndRestoreRawDbDetailed({
    Future<String?> Function()? pickerOverride,
  }) async {
    String? path;
    try {
      path = await _pickPath(pickerOverride);
    } catch (e, s) {
      logError('restore-raw-db-pick', e, s);
      return BackupImportOutcome.error(
        'The file picker failed. Please try again.',
      );
    }
    if (path == null) return const BackupImportOutcome.cancelled();
    try {
      if (!path.toLowerCase().endsWith('.db')) {
        return BackupImportOutcome.error('Choose a .db database file');
      }
      await DatabaseHelper.instance.restoreRawDatabase(path);
      return const BackupImportOutcome.success();
    } catch (e, s) {
      logError('restore-raw-db', e, s);
      return BackupImportOutcome.error(
        userErrorMessage(e, fallback: 'Restore failed. Please try again.'),
      );
    }
  }

  static Future<String?> pickAndRestoreRawDb() async {
    final outcome = await pickAndRestoreRawDbDetailed();
    return outcome.errorMessage;
  }

  static Future<DateTime?> lastBackupAt() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastBackupKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  static Future<void> markBackedUp() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastBackupKey, DateTime.now().toIso8601String());
  }

  static Future<bool> shouldShowBanner() async {
    final prefs = await SharedPreferences.getInstance();
    final dismissedRaw = prefs.getString(_dismissedKey);
    final dismissed = dismissedRaw == null
        ? null
        : DateTime.tryParse(dismissedRaw);
    if (dismissed != null && DateTime.now().difference(dismissed).inDays < 7) {
      return false;
    }
    final last = await lastBackupAt();
    if (last == null) return true;
    return DateTime.now().difference(last).inDays >= 30;
  }

  static Future<void> dismissBanner() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dismissedKey, DateTime.now().toIso8601String());
  }
}
