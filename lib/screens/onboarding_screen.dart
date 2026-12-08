import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/database_helper.dart';
import '../utils/app_colors.dart';
import '../utils/app_constants.dart';
import '../utils/app_logger.dart';
import '../utils/backup_service.dart';
import '../utils/snackbars.dart';
import '../widgets/brand_mark.dart';
import 'main_shell.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _currentPage = 0;

  static const _pages = [
    _PageData(
      icon: Icons.payments_outlined,
      title: 'Money',
      body:
          'Track credit sales and payments in one place. Partial payments are supported.\n\nAll amounts are stored to the centavo.',
    ),
    _PageData(
      icon: Icons.inventory_2_outlined,
      title: 'Shelf',
      body:
          'Tap items to mark them Well Stocked, Running Low, or Out of Stock.\n\nNo counting - a 30-second scan is enough.',
    ),
    _PageData(
      icon: Icons.shopping_basket_outlined,
      title: 'Shopping',
      body:
          'Mark items Running Low or Out and the Shopping List builds itself.\n\nShare it before heading to the market.',
    ),
    _PageData(
      icon: Icons.touch_app_outlined,
      title: 'Gestures',
      body:
          'Swipe a receipt right to mark it Fully paid — or tap its ⋮ button.\n\nHold a receipt or shelf card for Edit and more actions.\n\nTap shelf cards to cycle Well Stocked, Running Low, Out.',
    ),
    _PageData(
      icon: Icons.backup_outlined,
      title: 'Backup',
      body:
          'Your data stays on this device. Export a JSON or raw database backup regularly.\n\nRestore it here on a new phone.',
    ),
  ];

  bool get _isLastPage => _currentPage == _pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _completeOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('onboarding_version', kOnboardingVersion);
    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const MainShell()),
      );
    }
  }

  void _onNext() {
    if (_isLastPage) {
      _completeOnboarding();
    } else {
      _controller.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _onBack() {
    if (_currentPage == 0) return;
    _controller.previousPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  Future<void> _restoreBackup() async {
    String? path;
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      path = files.isEmpty ? null : files.first.path;
    } catch (e, s) {
      // B-06: picker failures are shown, never unhandled.
      logError('onboarding-pick', e, s);
      if (mounted) {
        showAutoDismissSnackBar(
          ScaffoldMessenger.of(context),
          message: 'The file picker failed. Please try again.',
        );
      }
      return;
    }
    if (path == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore a backup?'),
        content: const Text(
          'This replaces the empty database with the selected backup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      if (path.toLowerCase().endsWith('.json')) {
        final jsonString = await File(path).readAsString();
        final data = jsonDecode(jsonString) as Map<String, dynamic>;
        await DatabaseHelper.instance.importBackup(data);
      } else if (path.toLowerCase().endsWith('.db')) {
        await DatabaseHelper.instance.restoreRawDatabase(path);
        await DatabaseHelper.instance.database;
      } else {
        throw Exception('Choose a TalaKo .json or .db backup');
      }
      await BackupService.markBackedUp();
      if (!mounted) return;
      showAutoDismissSnackBar(
        ScaffoldMessenger.of(context),
        message: 'Backup restored successfully',
        icon: Icons.check_circle,
      );
      await _completeOnboarding();
    } catch (e, s) {
      logError('onboarding-restore', e, s);
      if (mounted) {
        showAutoDismissSnackBar(
          ScaffoldMessenger.of(context),
          message: userErrorMessage(
            e,
            fallback: 'Restore failed. Please try again.',
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _currentPage = i),
                itemBuilder: (_, i) {
                  final page = _pages[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (i == 0) ...[
                          const BrandMark(size: 40),
                          const SizedBox(height: 28),
                        ],
                        Icon(
                          page.icon,
                          size: 96,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 32),
                        Text(
                          page.title,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          page.body,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            height: 1.5,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        // DB-23: restore lives only on the Backup page.
                        if (i == _pages.length - 1) ...[
                          const SizedBox(height: 24),
                          OutlinedButton.icon(
                            onPressed: _restoreBackup,
                            icon: const Icon(Icons.restore, size: 18),
                            label: const Text('Restore a backup'),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: _currentPage > 0
                        ? TextButton(
                            onPressed: _onBack,
                            child: const Text('Back'),
                          )
                        : null,
                  ),
                  Expanded(
                    child: Semantics(
                      label: 'Page ${_currentPage + 1} of ${_pages.length}',
                      child: ExcludeSemantics(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(_pages.length, _buildDot),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _completeOnboarding,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(56, 48),
                    ),
                    child: const Text('Skip'),
                  ),
                  FilledButton(
                    onPressed: _onNext,
                    child: Text(_isLastPage ? 'Get Started' : 'Next'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDot(int index) {
    final isActive = index == _currentPage;
    return Container(
      margin: const EdgeInsets.only(right: 8),
      width: isActive ? 24 : 8,
      height: 8,
      decoration: BoxDecoration(
        color: isActive
            ? Theme.of(context).colorScheme.primary
            : AppColors.of(context).subtleText,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}

class _PageData {
  final IconData icon;
  final String title;
  final String body;

  const _PageData({
    required this.icon,
    required this.title,
    required this.body,
  });
}
