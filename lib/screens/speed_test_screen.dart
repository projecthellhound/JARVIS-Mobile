import 'dart:async';
import 'package:flutter/material.dart';

import '../nvidia_defaults.dart';
import '../services/nvidia_api_service.dart';
import '../services/settings_service.dart';
import '../theme/hud_theme.dart';

/// Aggregated result for a model candidate across runs.
class ModelBenchmarkEntry {
  final SpeedTestCandidate candidate;
  final Duration? ttft; // Time to first VISIBLE answer token
  final Duration? ttfs; // Time to first complete sentence
  final Duration? totalTime;
  final double? tps;
  final bool thinksFirst;
  final bool differentSettings;
  final String? status; // 'Available', 'Missing (404)', or error message
  final bool isError;
  final bool isRetired;

  const ModelBenchmarkEntry({
    required this.candidate,
    this.ttft,
    this.ttfs,
    this.totalTime,
    this.tps,
    this.thinksFirst = false,
    this.differentSettings = false,
    this.status,
    this.isError = false,
    this.isRetired = false,
  });
}

class SpeedTestScreen extends StatefulWidget {
  final SettingsService settingsService;

  const SpeedTestScreen({
    super.key,
    required this.settingsService,
  });

  @override
  State<SpeedTestScreen> createState() => _SpeedTestScreenState();
}

class _SpeedTestScreenState extends State<SpeedTestScreen> {
  final List<SpeedTestCandidate> _candidates = List.from(kDefaultSpeedTestCandidates);
  final List<ModelBenchmarkEntry> _results = [];
  bool _isRunning = false;
  String _currentStep = '';

  static const String _testPrompt =
      'Explain in two short sentences why the ocean appears blue.';

  Future<void> _runSpeedTest() async {
    final apiKey = await widget.settingsService.getApiKey();
    if (apiKey.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter an NVIDIA API key in Settings first.')),
      );
      return;
    }

    final baseUrl = await widget.settingsService.getBaseUrl();
    final extraFields = await widget.settingsService.getExtraFields();

    setState(() {
      _isRunning = true;
      _results.clear();
      _currentStep = 'Checking available models on server...';
    });

    final api = NvidiaApiService();
    Set<String> serverModels = {};

    // 1. Query {base}/models to verify availability
    try {
      final list = await api.listModels(apiKey: apiKey, baseUrl: baseUrl);
      serverModels = list.toSet();
    } catch (_) {
      // If /models listing fails (some endpoints disable GET /models), continue and test individually
    }

    for (final candidate in _candidates) {
      if (!mounted) break;

      setState(() {
        _currentStep = 'Benchmarking ${candidate.label}...';
      });

      // If server models were retrieved and this ID is missing, mark as retired / not available
      if (serverModels.isNotEmpty && !serverModels.contains(candidate.id)) {
        setState(() {
          _results.add(ModelBenchmarkEntry(
            candidate: candidate,
            status: 'retired / not available',
            isRetired: true,
            isError: false,
          ));
        });
        continue;
      }

      // Run 2 iterations to account for server warm-up and get an accurate measurement
      SpeedTestResult? bestRun;

      for (int run = 1; run <= 2; run++) {
        if (!mounted) break;
        setState(() {
          _currentStep = 'Testing ${candidate.label} (Pass $run of 2)...';
        });

        // Add minor pause between requests to respect free endpoint rate limits
        if (run > 1) await Future.delayed(const Duration(milliseconds: 600));

        final res = await api.benchmarkModel(
          apiKey: apiKey,
          modelId: candidate.id,
          baseUrl: baseUrl,
          prompt: _testPrompt,
          extraFieldsJson: extraFields,
        );

        if (res.error == null) {
          if (bestRun == null || (res.timeToFirstSentence != null &&
              bestRun.timeToFirstSentence != null &&
              res.timeToFirstSentence! < bestRun.timeToFirstSentence!)) {
            bestRun = res;
          }
        } else {
          // If first run errored, store error
          bestRun ??= res;
        }
      }

      if (!mounted) break;

      if (bestRun != null && bestRun.error == null) {
        setState(() {
          _results.add(ModelBenchmarkEntry(
            candidate: candidate,
            ttft: bestRun!.timeToFirstToken,
            ttfs: bestRun.timeToFirstSentence,
            totalTime: bestRun.totalTime,
            tps: bestRun.tokensPerSecond,
            thinksFirst: bestRun.thinksFirst,
            differentSettings: bestRun.retriedWithoutExtra,
            isError: false,
          ));
        });
      } else {
        final err = bestRun?.error ?? 'Error during test';
        final isRetired = err.contains('410') ||
            err.contains('404') ||
            err.contains('retired or not available') ||
            err.contains('not listed');
        setState(() {
          _results.add(ModelBenchmarkEntry(
            candidate: candidate,
            status: isRetired ? 'retired / not available' : err,
            isRetired: isRetired,
            isError: !isRetired,
          ));
        });
      }
    }

    api.dispose();
    if (mounted) {
      setState(() {
        _isRunning = false;
        _currentStep = '';
        // Sort: Successful runs sorted by TTFS ascending; retired and errors at bottom
        _results.sort((a, b) {
          if (a.isRetired && !b.isRetired) return 1;
          if (!a.isRetired && b.isRetired) return -1;
          if (a.isError && !b.isError) return 1;
          if (!a.isError && b.isError) return -1;
          final aTime = a.ttfs?.inMilliseconds ?? 999999;
          final bTime = b.ttfs?.inMilliseconds ?? 999999;
          return aTime.compareTo(bTime);
        });
      });
    }
  }

  Future<void> _useModel(String modelId) async {
    await widget.settingsService.setModel(modelId);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Active model set to: $modelId')),
      );
    }
  }

  void _addCandidateDialog() {
    final ctl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: HudTheme.bgRaised,
        title: const Text('Add Candidate Model'),
        content: TextField(
          controller: ctl,
          decoration: const InputDecoration(
            labelText: 'Model ID',
            hintText: 'org/model-name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCEL', style: TextStyle(color: HudTheme.textMuted)),
          ),
          TextButton(
            onPressed: () {
              final id = ctl.text.trim();
              if (id.isNotEmpty) {
                setState(() {
                  _candidates.add(SpeedTestCandidate(
                    id: id,
                    label: id.split('/').last,
                  ));
                });
              }
              Navigator.pop(ctx);
            },
            child: const Text('ADD', style: TextStyle(color: HudTheme.cyan)),
          ),
        ],
      ),
    );
  }

  String _fmt(Duration? d) {
    if (d == null) return '—';
    return '${d.inMilliseconds} ms';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MODEL SPEED TEST'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add, color: HudTheme.cyan),
            tooltip: 'Add candidate model',
            onPressed: _isRunning ? null : _addCandidateDialog,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        children: [
          // Banner / Control panel
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: HudTheme.bgRaised,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: HudTheme.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'BENCHMARK CANDIDATES',
                  style: TextStyle(
                    color: HudTheme.cyan,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Measures visible Time to First Token (TTFT) and Time to First Sentence (TTFS). '
                  'Models are tested twice; if chat_template_kwargs is rejected, it retries automatically.',
                  style: TextStyle(color: HudTheme.textSecondary, fontSize: 12, height: 1.3),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isRunning ? null : _runSpeedTest,
                    icon: _isRunning
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: HudTheme.cyan),
                          )
                        : const Icon(Icons.speed, size: 18),
                    label: Text(_isRunning ? 'BENCHMARKING...' : 'RUN BENCHMARK'),
                  ),
                ),
              ],
            ),
          ),
          if (_currentStep.isNotEmpty) ...[
            const SizedBox(height: 10),
            Center(
              child: Text(
                _currentStep,
                style: const TextStyle(color: HudTheme.orange, fontSize: 12),
              ),
            ),
          ],
          const SizedBox(height: 18),

          // Results Section
          if (_results.isNotEmpty) ...[
            const Text(
              'RESULTS (SORTED BY TTFS)',
              style: TextStyle(
                color: HudTheme.cyan,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 16,
                headingRowColor: WidgetStateProperty.all(HudTheme.bgRaised),
                dataRowColor: WidgetStateProperty.all(HudTheme.bg2),
                columns: const [
                  DataColumn(label: Text('Model', style: TextStyle(color: HudTheme.cyan, fontSize: 12))),
                  DataColumn(label: Text('TTFS', style: TextStyle(color: HudTheme.cyan, fontSize: 12))),
                  DataColumn(label: Text('TTFT', style: TextStyle(color: HudTheme.cyan, fontSize: 12))),
                  DataColumn(label: Text('TPS', style: TextStyle(color: HudTheme.cyan, fontSize: 12))),
                  DataColumn(label: Text('Action', style: TextStyle(color: HudTheme.cyan, fontSize: 12))),
                ],
                rows: _results.map((r) {
                  return DataRow(
                    cells: [
                      // Model name with tags & badges
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  r.candidate.label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: r.candidate.isDesktopDefault ? FontWeight.bold : FontWeight.normal,
                                    color: r.isError ? HudTheme.textMuted : HudTheme.textPrimary,
                                  ),
                                ),
                                if (r.candidate.isDesktopDefault) ...[
                                  const SizedBox(width: 4),
                                  const Text('⭐', style: TextStyle(fontSize: 10)),
                                ],
                              ],
                            ),
                            if (r.thinksFirst)
                              Container(
                                margin: const EdgeInsets.only(top: 2),
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                decoration: BoxDecoration(
                                  color: HudTheme.orangeDim,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: HudTheme.orange, width: 0.5),
                                ),
                                child: const Text(
                                  'thinks first',
                                  style: TextStyle(color: HudTheme.orangeText, fontSize: 9),
                                ),
                              ),
                            if (r.differentSettings)
                              Container(
                                margin: const EdgeInsets.only(top: 2),
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                decoration: BoxDecoration(
                                  color: HudTheme.cyanDim,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: HudTheme.cyan, width: 0.5),
                                ),
                                child: const Text(
                                  'different settings',
                                  style: TextStyle(color: HudTheme.cyan, fontSize: 9),
                                ),
                              ),
                            if (r.isRetired)
                              Container(
                                margin: const EdgeInsets.only(top: 2),
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                decoration: BoxDecoration(
                                  color: HudTheme.bg2,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: HudTheme.textMuted, width: 0.5),
                                ),
                                child: const Text(
                                  'retired / not available',
                                  style: TextStyle(color: HudTheme.textMuted, fontSize: 9),
                                ),
                              ),
                            if (r.isError && !r.isRetired)
                              Text(
                                r.status ?? 'Failed',
                                style: const TextStyle(color: HudTheme.danger, fontSize: 10),
                              ),
                          ],
                        ),
                      ),
                      DataCell(Text((r.isError || r.isRetired) ? '—' : _fmt(r.ttfs), style: const TextStyle(fontSize: 12))),
                      DataCell(Text((r.isError || r.isRetired) ? '—' : _fmt(r.ttft), style: const TextStyle(fontSize: 12))),
                      DataCell(Text((r.isError || r.isRetired) ? '—' : (r.tps?.toStringAsFixed(1) ?? '—'), style: const TextStyle(fontSize: 12))),
                      DataCell(
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            minimumSize: const Size(60, 28),
                          ),
                          onPressed: (r.isError || r.isRetired) ? null : () => _useModel(r.candidate.id),
                          child: const Text('Use', style: TextStyle(fontSize: 11)),
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
