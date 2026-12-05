import 'package:flutter/material.dart';

import 'display_date.dart';
import 'store.dart';

class RecoveryPage extends StatelessWidget {
  final LedgerStore store;
  const RecoveryPage({super.key, required this.store});

  String titleFor(String kind) => switch (kind) {
    'uploaded' => 'Buluta gönderildi',
    'downloaded' => 'Buluttan alındı',
    'recovered' => 'Bulut geçmişinden kurtarıldı',
    'import' => 'Dosyadan içe aktarıldı',
    'export_json' => 'JSON dosyasına dışa aktarıldı',
    'export_csv' => 'CSV dosyasına dışa aktarıldı',
    _ => 'Aktarım',
  };

  IconData iconFor(String kind) => switch (kind) {
    'uploaded' => Icons.cloud_upload_outlined,
    'downloaded' => Icons.cloud_download_outlined,
    'recovered' => Icons.restore_outlined,
    'import' => Icons.file_download_outlined,
    _ => Icons.file_upload_outlined,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Aktarım geçmişi')),
    body: FutureBuilder<List<Map<String, Object?>>>(
      future: store.db.query('activity', orderBy: 'id DESC', limit: 100),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Geçmiş açılamadı: ${snapshot.error}'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data!.isEmpty) {
          return const Center(child: Text('Henüz aktarım yok.'));
        }
        return ListView.builder(
          itemCount: snapshot.data!.length,
          itemBuilder: (context, index) {
            final row = snapshot.data![index];
            final kind = row['kind'] as String;
            return ListTile(
              leading: Icon(iconFor(kind)),
              title: Text(titleFor(kind)),
              subtitle: Text(displayDate(row['created_at'])),
              trailing: Text('${row['count']} kayıt'),
            );
          },
        );
      },
    ),
  );
}
