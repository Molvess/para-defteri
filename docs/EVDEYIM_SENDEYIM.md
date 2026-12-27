# EvdeyimSendeyim (Issue #1) — Teknik Mimari ve Veritabanı Dokümantasyonu

**Migration dosyaları:**
- `supabase/migrations/202612270001_evdeyim_sendeyim.sql` (temel şema, RLS ve 16 istemci RPC'si)
- `supabase/migrations/202612270002_evdeyim_enhancements.sql` (gizli görünen ad değiştirme limiti ve yönetici sıfırlama fonksiyonu)

**Hedef motor:** Supabase PostgreSQL 15+ (eklenti bağımlılığı yok; `gen_random_uuid()` ve yerleşik `pg_catalog` fonksiyonları kullanılır).

## 1. Mimari Özet

EvdeyimSendeyim, Para Defteri kullanıcılarının iki farklı ortak senaryoyu çift taraflı onay ile yönetmesini sağlar:

1. **Grup harcamaları (`shared_groups` + `shared_expenses` + `shared_obligations`):** Davet koduyla kurulan gruplarda bir harcama eşit (`equal`) veya özel pay (`custom`) ile bölüştürülür. Ödeyen kişinin kendi payı `payer_share_cents` alanında tutulur ve borç oluşturmaz; diğer katılımcılar için ayrı `shared_obligations` kayıtları `pending_approval` durumunda açılır.
2. **Bireysel karşılıklı borçlar (`shared_obligations`):** `group_id` ve `expense_id` alanları `NULL` olan, kullanıcı kodu (`PD-XXXXXX`) veya e-posta ile bulunan iki hesap arasında karşılıklı onayla açılan borç/alacak kayıtlarıdır.

### Veri Modeli (`public.*`)

| Tablo | Görevi | Temel Kısıtlar |
| --- | --- | --- |
| `shared_profiles` | Görünen ad, benzersiz `PD-XXXXXX` kullanıcı kodu ve gizli `display_name_change_count` sayacı | `user_id` PK (`auth.users` FK), `user_code` UNIQUE, `display_name_change_count >= 0` (istemciye dönmez) |
| `shared_groups` | Ortak harcama grupları | `archived` bayrağı, boş olmayan ad (1–80 karakter) |
| `shared_group_members` | Grup üyelikleri ve roller (`admin`, `member`) | `(group_id, user_id)` PK |
| `shared_group_invites` | Süreli ve opsiyonel limitli `XXXX-XXXX` davet kodları | `code` UNIQUE, `max_uses > 0`, `use_count <= max_uses`, `revoked_at` |
| `shared_expenses` | Grup harcama başlığı, toplamı, ödeyeni ve sürümü | `total_cents > 0`, `0 <= payer_share_cents <= total_cents`, `version > 0` |
| `shared_obligations` | Grup payı veya bireysel karşılıklı borç satırı | `cents > 0`, `creditor_id <> debtor_id`, `UNIQUE (expense_id, debtor_id)` |
| `shared_events` | Denetim ve hareket geçmişi | `identity` PK; e-posta ve davet kodu yazılmaz |

### Temel Tasarım İlkeleri

- **Kuruş tabanlı tam sayı aritmetiği:** Tüm para alanları `bigint` kuruş cinsinden tutulur (`total_cents`, `payer_share_cents`, `cents`, `previous_cents`). `create_group_expense` ve `update_group_expense`, payların tam toplamının `total_cents` değerine eşit olduğunu sunucu tarafında doğrular.
- **Eşzamanlılık ve kilit sırası:** Tüm grup yazmaları `pg_advisory_xact_lock(hashtextextended('evdeyim:group:' || group_id, 0))` ile, tekil borç geçişleri `pg_advisory_xact_lock(hashtextextended('evdeyim:obligation:' || obligation_id, 0))` ve `SELECT ... FOR UPDATE` ile serileştirilir. `join_group_by_code` önce davet kimliğinden `group_id` okur, ardından grup advisory kilidini alıp davet satırını kilitler; böylece `rotate_group_invite` ile deadlock oluşmaz.
- **Yeniden eklenen üye güvenliği:** `shared_obligations` üzerinde `UNIQUE (expense_id, debtor_id)` kısıtı vardır (PostgreSQL standart `NULLS DISTINCT` davranışı sayesinde bireysel borçlarda `expense_id IS NULL` çakışmaz). Harcamadan çıkarılıp `cancelled` yapılan bir üye sonraki düzenlemede tekrar eklenirse yeni satır eklemek yerine mevcut satır yeni sürümle yeniden `pending_approval` durumuna aktive edilir.

### RPC Yüzeyi (16 Fonksiyon)

| RPC | Yetkili Rol / Koşul | İşlev |
| --- | --- | --- |
| `ensure_shared_profile(p_display_name)` | `authenticated` | Profili oluşturur (`PD-XXXXXX`) veya görünen adı günceller (gizli 10 değişiklik limiti uygulanır; sayaç dönmez) |
| `lookup_shared_user(p_identifier)` | `authenticated` | `user_code` veya tam e-posta ile karşı tarafı bulur (e-posta dönmez; profil yoksa oluşturur) |
| `create_shared_group(p_name, p_description)` | `authenticated` | Grup + `admin` üyelik + 7 günlük davet kodu oluşturur |
| `rotate_group_invite(p_group_id, p_ttl_hours, p_max_uses)` | Grup `admin` | Aktif davetleri iptal edip 1–720 saatlik yeni `XXXX-XXXX` kod üretir |
| `revoke_group_invite(p_group_id)` | Grup `admin` | Grubun aktif davet kodlarını iptal eder |
| `join_group_by_code(p_code)` | `authenticated` | Normalize edilmiş kodla geçerli daveti kilitleyip üyeyi ekler |
| `leave_shared_group(p_group_id)` | Grup üyesi | Açık borç yoksa ayrılır; son admin giderse en eski üyeyi admin yapar, üye kalmazsa grubu arşivler |
| `create_group_expense(...)` | Grup üyesi | Pay toplamını doğrular, harcamayı ve ödeyen dışındaki üyelere `pending_approval` borçları açar |
| `update_group_expense(...)` | `created_by`, eski `payer_id` veya `admin` | Sürüm artırır, `settled` payları korur, yalnızca değişen/yeni üyelerden yeniden onay ister |
| `create_mutual_debt(...)` | `authenticated` | Karşı taraf onayı bekleyen bireysel borç/alacak talebi açar |
| `update_mutual_debt(...)` | Borcun tarafları (`settled`/`cancelled` hariç) | Tutarı/bilgiyi günceller, `previous_cents` kaydeder ve karşı taraftan yeniden onay ister |
| `respond_shared_obligation(p_obligation_id, p_approve, p_reason)` | `approval_required_by` | `pending_approval` kaydı `active` veya `disputed` durumuna geçirir |
| `mark_obligation_paid(p_obligation_id, p_note)` | `debtor_id` | `active` borcu ödeme notuyla `payment_pending` durumuna geçirir |
| `confirm_obligation_payment(p_obligation_id, p_confirm, p_reason)` | `creditor_id` | `payment_pending` kaydı `settled` yapar veya reddedip `active` durumuna döndürür |
| `cancel_shared_obligation(p_obligation_id)` | `created_by` | `pending_approval` veya `disputed` kaydı `cancelled` yapar |
| `get_evdeyim_overview()` | `authenticated` | Profil, aktif gruplar (admin için `active_invite`), görünür borçlar ve son 100 olayı tek çağrıda döner |

## 2. Durum Makinesi (`shared_obligations.status`)

```
                    +--------------------+
                    |  pending_approval  | <----+ (harcama/borç düzenlemesi)
                    +--------------------+      |
                      |       |        |        |
         onayla       |  itiraz|  iptal |        |
   (approval_req_by)  |       | (creator)       |
                      v       v        v        |
                 +--------+ +----------+ +-----------+
                 | active | | disputed | | cancelled |
                 +--------+ +----------+ +-----------+
                   |    ^        |              ^
        ödedim     |    | red    | iptal        | (harcamadan çıkarılma)
       (debtor)    |    |(cred.) |(creator)-----+
                   v    |        |
             +-----------------+ | (düzenleme ile
             | payment_pending | |  pending_approval'a
             +-----------------+ |  döner)
                     |
          teslim aldım (creditor)
                     v
                +---------+
                | settled |  (değiştirilemez / çıkarılamaz)
                +---------+
```

### Geçiş ve Koruma Kuralları

- **Onaylama (`respond_shared_obligation`):** Yalnızca `approval_required_by = auth.uid()` ve `status = 'pending_approval'` iken çalışır. Onayda `approved_at = now()`, `previous_cents = null` ve `dispute_reason = null` olur; itirazda `status = 'disputed'` ve `dispute_reason` kaydedilir.
- **Ödeme akışı (`mark_obligation_paid` -> `confirm_obligation_payment`):** Borçlu tek başına borcu kapatamaz; yalnızca `payment_pending` aşamasına geçirir. Alacaklı `true` verirse `settled` (`settled_at = now()`) olur; `false` verirse `active` durumuna döner (`payment_marked_at = null`, `payment_note = null`, `dispute_reason` güncellenir).
- **Seçici yeniden onay (`update_group_expense`):**
  - `settled` durumundaki bir payın tutarı değiştirilemez, borçlusu harcamadan çıkarılamaz veya ödeyen yapılamaz, bu pay varken harcamanın ödeyeni değiştirilemez.
  - Tutarı, ödeyeni, başlığı veya tarihi değişen mevcut borçlar (`settled` hariç) `previous_cents = old.cents`, `status = 'pending_approval'`, `approval_required_by = debtor_id`, `version = version + 1` olur.
  - Hiçbir alanı değişmeyen `active`, `payment_pending` veya `settled` payların durumu korunur.
  - Çıkarılan (ve `settled` olmayan) paylar `cancelled` yapılır; yeni eklenen veya önceden `cancelled` olup yeniden eklenen üyelere `pending_approval` açılır.
- **Gruptan ayrılma (`leave_shared_group`):** Kullanıcının grupta `pending_approval`, `active`, `disputed` veya `payment_pending` durumunda alacak veya borcu varsa ayrılma engellenir.

## 3. RLS ve Güvenlik Garantileri

1. **Sıfır doğrudan tablo yetkisi + RLS (`Row Level Security`):**
   - 7 tablonun tamamında `ENABLE ROW LEVEL SECURITY` etkindir.
   - `anon`, `authenticated` ve `public` rollerinin tüm tablo yetkileri (`REVOKE ALL`) kaldırılmıştır; hiçbir tabloda `INSERT`, `UPDATE` veya `DELETE` politikası yoktur.
   - Derinlikte savunma için yalnızca minimal `SELECT` politikaları tanımlanmıştır ve özyinelemeli RLS hatasını (`42P17`) önlemek üzere sadece `auth.uid()` kullanan `SECURITY DEFINER` yardımcı fonksiyonlar (`_evdeyim_me_in_group`, `_evdeyim_me_is_group_admin`, `_evdeyim_me_can_see_profile`, `_evdeyim_me_can_see_obligation`) kullanılır.
2. **Güvenli RPC sınırları:**
   - Tüm 16 RPC `SECURITY DEFINER SET search_path = public, pg_temp` olarak tanımlıdır.
   - `public` ve `anon` rollerinden `EXECUTE` alınmış, yalnızca `authenticated` rolüne verilmiştir; her fonksiyon ilk satırda `auth.uid() IS NULL` kontrolü yapar.
   - Dahili yardımcı fonksiyonlar (`_evdeyim_random_code`, `_evdeyim_default_display_name`, `_evdeyim_ensure_profile_for_user`, `_evdeyim_create_invite`) `authenticated` dahil tüm istemci rollerine kapalıdır.
3. **Davet kodu güvenliği:**
   - Davet kodu yalnızca mevcut kimlik doğrulamalı bir kullanıcının gruba katılması içindir; hiçbir koşulda oturum açma yerine geçmez.
   - `shared_group_invites` tablosu ve `get_evdeyim_overview().groups[*].active_invite` alanı yalnızca grup yöneticilerine (`role = 'admin'`) görünür. Normal üyeler için `active_invite` her zaman `null` döner ve olay kayıtlarına davet kodu yazılmaz.
   - Kodlar 32 karakterli karışıklık önleyici alfabeyle (`ABCDEFGHJKLMNPQRSTUVWXYZ23456789`) `XXXX-XXXX` biçiminde üretilir, süre (`1..720` saat), iptal (`revoked_at`) ve kullanım limiti (`max_uses`) denetlenir.
4. **E-posta gizliliği:**
   - `lookup_shared_user` yalnızca tam eşleşen e-posta veya kullanıcı koduyla arama yapar; dönüş nesnesinde (`{user_id, display_name, user_code}`) hiçbir zaman e-posta adresi yer almaz.

## 4. Gizlilik ve Kişisel Defter İzolasyonu

- Mevcut kişisel bulut tabloları (`public.ledger_items`, `public.ledger_operations`, `public.ledger_history`) ve bunların RPC fonksiyonları (`apply_ledger_change`, `get_ledger_snapshot`) bu migration tarafından **hiç değiştirilmez** ve bunlara hiçbir yabancı anahtar veya sorgu bağımlılığı eklenmez.
- Kişisel defterdeki yerel borçlar, kişi kayıtları, IBAN bilgileri, kişi fotoğrafları ve yerel hatırlatıcılar EvdeyimSendeyim tablolarına aktarılmaz ve grup üyeleriyle paylaşılmaz.
- Hesapsız çevrimdışı yerel kullanım mevcut haliyle bozulmadan çalışmaya devam eder; EvdeyimSendeyim yalnızca oturum açmış kullanıcılar tarafından isteğe bağlı kullanılır.

## 5. V2 Geliştirmeleri (Gizli Ad Limiti, QR Payload ve Sessiz Yenileme)

### 5.1 Gizli Görünen Ad Değiştirme Limiti ve Yönetici Sıfırlama

- `public.shared_profiles.display_name_change_count` sütunu (`int not null default 0 check (display_name_change_count >= 0)`) yalnızca sunucu tarafında tutulur.
- `ensure_shared_profile` ve `get_evdeyim_overview` dönüş JSON'larına `display_name_change_count` veya kalan hak bilgisi **hiç eklenmez**; kullanıcı arayüzünde sayaç/limit gösterilmez.
- **Kural:** İlk otomatik profil oluşturma sayacı `0` bırakır. Mevcut görünen adla aynı değer gönderildiğinde sayaç artmaz ve hata oluşmaz. Farklı bir ada geçişte sayaç `1` artar; `10` değişikliğe ulaşan kullanıcı yeni bir ad denediğinde `Görünen ad değiştirme sınırına ulaştınız. Yardım için yöneticiyle iletişime geçin.` hatası alır.
- **Yönetici Sıfırlama Fonksiyonu (`public.admin_reset_display_name_limit`):** `public`, `anon` ve `authenticated` rollerinden tamamen kaldırılmıştır (`REVOKE ALL`). Normal kullanıcılar çağırıp sınırını sıfırlayamaz; yalnızca Supabase SQL Editor (`postgres` / `service_role`) üzerinden yönetici tarafından çalıştırılabilir:

```sql
-- Kullanıcı kodu ile sıfırlama (tire/boşluk toleranslı)
select public.admin_reset_display_name_limit('PD-XXXXXX');

-- E-posta adresi ile sıfırlama (büyük/küçük harf duyarsız)
select public.admin_reset_display_name_limit('kullanici@ornek.com');

-- Kullanıcı UUID ile sıfırlama
select public.admin_reset_display_name_limit('00000000-0000-0000-0000-000000000000');

-- Tüm kullanıcıların sayacını sıfırlama ('ALL', boş string veya parametresiz)
select public.admin_reset_display_name_limit('ALL');
```

- Tekil sıfırlama `{ "scope": "user", "user_id": ..., "user_code": ..., "display_name": ..., "previous_count": ..., "reset_count": 1 }`, toplu sıfırlama `{ "scope": "all", "reset_count": ... }` döner.

### 5.2 QR Kod Payload Biçimleri

- **Grup davet QR kodu:** `paradefteri://invite/XXXX-XXXX`
  - Davet kodu giriş alanına 4 karakter yazıldığında otomatik `-` eklenir; QR okutulduğunda veya URI yapıştırıldığında kod `XXXX-XXXX` olarak normalize edilir.
  - Yalnızca grup davet akışı `paradefteri://invite/...` ve 8 haneli davet kodlarını kabul eder (`paradefteri://user/...` reddedilir).
- **Kullanıcı QR kodu:** `paradefteri://user/PD-XXXXXX`
  - Karşılıklı borç ekranında okutulduğunda kullanıcı kodu doldurulur ve `lookupUser` ile anında doğrulanır (`paradefteri://invite/...` reddedilir).
- Her iki QR diyaloğunda ham metin kodu (`XXXX-XXXX` veya `PD-XXXXXX`) her zaman görünür ve kopyalanabilir tutulur.

### 5.3 Çaktırmadan Arka Plan Yenileme (Silent Refresh)

- `SharedLedgerRepository.watchChanges({Duration interval = const Duration(seconds: 8)})` akışı:
  - `SupabaseSharedRepository` tarafında hem her başarılı yazma RPC'si sonrasında anında sinyal üretir hem de aktif oturum varken varsayılan `8` saniye aralıkla arka plan yenileme tetikler; abonelik iptal edildiğinde (`onCancel`) zamanlayıcı ve iç akış aboneliği sızıntı bırakmadan kapatılır.
  - `InMemorySharedRepository` zamanlayıcı başlatmaz; yalnızca başarılı mutasyonlarda anlık yayın yapar (widget testlerinde `pumpAndSettle()` kilitlenmez ve çok kullanıcılı senaryolarda anında reaktif güncelleme sağlar).
- EvdeyimSendeyim ekranları (`EvdeyimSendeyimPage`, `EvdeyimGroupPage`) `watchChanges` tetiklemelerinde, kullanıcı aksiyonları sonrasında ve uygulama ön plana döndüğünde (`AppLifecycleState.resumed`) tam ekran yükleme göstergesi açmadan sessizce `fetchOverview()` çağırır; geçici ağ hatalarında mevcut ekran verisi silinmez.

## 6. Supabase SQL Editor'a Uygulama Adımları

1. Supabase Dashboard > **SQL Editor** ekranını proje sahibi (`postgres`) olarak açın.
2. Önceki kişisel defter migration'larının (`202612030001_private_ledger.sql` ve `202612030002_snapshot.sql`) zaten uygulandığından emin olun.
3. Önce `supabase/migrations/202612270001_evdeyim_sendeyim.sql`, ardından `supabase/migrations/202612270002_evdeyim_enhancements.sql` dosyasının tamamını yapıştırıp **Run** ile çalıştırın. Her iki dosya da idempotent (`if not exists`, `drop policy if exists`, `create or replace function`) yazıldığı için tekrar çalıştırılması güvenlidir.
4. Uygulama sonrası aşağıdaki doğrulama sorgularını çalıştırarak tabloların, RLS durumunun ve RPC izinlerinin doğru kurulduğunu kontrol edin:

```sql
-- 1) 7 tablonun tümünde RLS açık olmalı
select tablename, rowsecurity
from pg_tables
where schemaname = 'public'
  and tablename like 'shared_%'
order by tablename;

-- 2) anon/authenticated rollerinin doğrudan tablo yetkisi olmamalı (0 satır dönmeli)
select grantee, table_name, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name like 'shared_%'
  and grantee in ('anon', 'authenticated', 'public');

-- 3) 16 public RPC sadece authenticated rolüne açık olmalı (anon/public olmamalı)
select routine_name, grantee, privilege_type
from information_schema.role_routine_grants
where routine_schema = 'public'
  and routine_name in (
    'ensure_shared_profile', 'lookup_shared_user', 'create_shared_group',
    'rotate_group_invite', 'revoke_group_invite', 'join_group_by_code',
    'leave_shared_group', 'create_group_expense', 'update_group_expense',
    'create_mutual_debt', 'update_mutual_debt', 'respond_shared_obligation',
    'mark_obligation_paid', 'confirm_obligation_payment',
    'cancel_shared_obligation', 'get_evdeyim_overview'
  )
  and grantee in ('anon', 'authenticated', 'public')
order by routine_name, grantee;

-- 4) Dahili ve yönetici fonksiyonları anon/authenticated/public için kapalı olmalı (0 satır dönmeli)
select routine_name, grantee, privilege_type
from information_schema.role_routine_grants
where routine_schema = 'public'
  and routine_name in (
    '_evdeyim_ensure_profile_for_user',
    'admin_reset_display_name_limit'
  )
  and grantee in ('anon', 'authenticated', 'public');
```

5. İsteğe bağlı olarak PostgREST şema önbelleğini anında yenilemek için şu komutu çalıştırın:

```sql
notify pgrst, 'reload schema';
```

6. Canlı doğrulamayı yalnızca sentetik test hesapları ve sentetik tutarlarla yapın; gerçek kişi adları, IBAN'lar veya kişisel defter verileri kullanmayın.
