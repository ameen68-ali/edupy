import 'package:flutter/material.dart';

import '../services/settings_service.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = SettingsService.instance;
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const ListTile(title: Text('Appearance')),
              ListTile(
                title: const Text('Theme'),
                trailing: DropdownButton<ThemeMode>(
                  value: s.themeMode,
                  onChanged: (v) {
                    if (v != null) {
                      s.setThemeMode(v);
                    }
                  },
                  items: const [
                    DropdownMenuItem(
                      value: ThemeMode.system,
                      child: Text('System'),
                    ),
                    DropdownMenuItem(
                      value: ThemeMode.light,
                      child: Text('Light'),
                    ),
                    DropdownMenuItem(
                      value: ThemeMode.dark,
                      child: Text('Dark'),
                    ),
                  ],
                ),
              ),
              const Divider(),
              const ListTile(title: Text('Notebook editor')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Editor font size: ${s.editorFontSize.toStringAsFixed(0)}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Slider(
                value: s.editorFontSize,
                min: 11,
                max: 22,
                divisions: 11,
                label: s.editorFontSize.toStringAsFixed(0),
                onChanged: s.setEditorFontSize,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Indent: ${s.indentSize} spaces',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Slider(
                value: s.indentSize.toDouble(),
                min: 2,
                max: 8,
                divisions: 6,
                label: '${s.indentSize}',
                onChanged: (v) => s.setIndentSize(v.round()),
              ),
              SwitchListTile(
                title: const Text('New cells start as Markdown'),
                subtitle: const Text(
                  'When adding a cell, prefer Markdown instead of Code.',
                ),
                value: s.defaultNewCellIsMarkdown,
                onChanged: s.setDefaultNewCellIsMarkdown,
              ),
              SwitchListTile(
                title: const Text('Wrap lines in code editor'),
                subtitle: const Text(
                  'Long lines wrap instead of scrolling horizontally.',
                ),
                value: s.editorLineWrap,
                onChanged: s.setEditorLineWrap,
              ),
              SwitchListTile(
                title: const Text('Markdown split view'),
                subtitle: const Text(
                  'Show editor and preview side by side when editing Markdown.',
                ),
                value: s.markdownSplitPreview,
                onChanged: s.setMarkdownSplitPreview,
              ),
              const Divider(),
              const ListTile(title: Text('Kernel')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Cell timeout: ${s.cellTimeoutSeconds}s',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Slider(
                value: s.cellTimeoutSeconds.toDouble(),
                min: 30,
                max: 600,
                divisions: 57,
                label: '${s.cellTimeoutSeconds}s',
                onChanged: (v) => s.setCellTimeoutSeconds(v.round()),
              ),
              SwitchListTile(
                title: const Text('Kernel debug log'),
                subtitle: const Text(
                  'Record kernel run summaries (for troubleshooting).',
                ),
                value: s.debugKernelLogging,
                onChanged: s.setDebugKernelLogging,
              ),
              const Divider(),
              const ListTile(
                title: Text('Sync'),
                subtitle: Text(
                  'Cloud sync is not available in this build; projects stay on device.',
                ),
              ),
              const Divider(),
              ListTile(
                title: const Text('Reset onboarding tips'),
                subtitle: const Text(
                  'Show welcome tips again the next time you open Home.',
                ),
                trailing: const Icon(Icons.replay),
                onTap: () async {
                  await s.setOnboardingDone(false);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Tips will show when you return to Home.',
                        ),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
