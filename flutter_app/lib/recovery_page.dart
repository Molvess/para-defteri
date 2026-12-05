import 'package:flutter/material.dart';

import 'cloud_sync.dart';
import 'display_date.dart';

class RecoveryPage extends StatefulWidget {
  final CloudSync sync;
  const RecoveryPage({super.key, required this.sync});
  @override
  State<RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends State<RecoveryPage> {
  late Future<List<Map<String, dynamic>>> history = widget.sync.recentHistory();
  bool busy = false;
  String? error;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Değişiklik geçmişi')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: history,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data!.isEmpty) {
          return const Center(child: Text('Henüz geçmiş yok.'));
        }
        return ListView(
          children: [
            if (error != null) ListTile(title: Text(error!)),
            for (final row in snapshot.data!)
              ListTile(
                title: Text(
                  row['deleted'] == true
                      ? 'Silindi: ${row['payload']?['name'] ?? 'Kayıt'}'
                      : row['kind'] == 'debts'
                      ? '${row['payload']?['name'] ?? 'Borç'}'
                      : '${row['payload']?['name'] ?? 'Kişi'}',
                ),
                subtitle: Text(
                  'Sürüm ${row['revision']} · ${displayDate(row['changed_at'])}',
                ),
                trailing: TextButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final yes = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: const Text('Bu sürümü geri yükle?'),
                              content: const Text(
                                'Seçilen sürüm yeni bir değişiklik olarak kaydedilir ve diğer cihazlara eşitlenir.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c, false),
                                  child: const Text('Vazgeç'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(c, true),
                                  child: const Text('Geri yükle'),
                                ),
                              ],
                            ),
                          );
                          if (yes != true || !mounted) return;
                          setState(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            await widget.sync.restore(row);
                            if (mounted) {
                              setState(
                                () => history = widget.sync.recentHistory(),
                              );
                            }
                          } catch (e) {
                            if (mounted) setState(() => error = '$e');
                          } finally {
                            if (mounted) setState(() => busy = false);
                          }
                        },
                  child: const Text('Geri yükle'),
                ),
              ),
          ],
        );
      },
    ),
  );
}
