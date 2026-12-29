import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../providers/exercise_search_providers.dart';

class ExerciseSearchBar extends ConsumerStatefulWidget {
  const ExerciseSearchBar({super.key});

  @override
  ConsumerState<ExerciseSearchBar> createState() => _ExerciseSearchBarState();
}

class _ExerciseSearchBarState extends ConsumerState<ExerciseSearchBar> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: TextField(
        controller: _controller,
        autofocus: false,
        decoration: InputDecoration(
          hintText: '운동 검색 (이름 · 초성)',
          hintStyle: const TextStyle(color: AppTheme.muted),
          prefixIcon: const Icon(Icons.search, color: AppTheme.primary),
          suffixIcon: _controller.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear, color: AppTheme.muted),
                  onPressed: () {
                    _controller.clear();
                    ref.read(exerciseSearchProvider.notifier).updateQuery('');
                  },
                )
              : null,
          filled: true,
          fillColor: AppTheme.page,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppTheme.primary, width: 1.5),
          ),
        ),
        onChanged: (value) {
          ref.read(exerciseSearchProvider.notifier).updateQuery(value);
          setState(() {});
        },
      ),
    );
  }
}
