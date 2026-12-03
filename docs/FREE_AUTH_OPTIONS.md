# Ücretsiz çevrimiçi hesap seçenekleri (2026-12-03)

Google girişi kullanıcı isteğiyle ertelendi ve Flutter arayüzünden çıkarıldı.
E-posta doğrulama ve şifre sıfırlama bağlantısının Android dönüş adresi korunur.
Seçilen yol Supabase + Brevo Free SMTP'dir. 2026-12-03 tarihinde
`auth.molvess.me` alan adı dört DNS kaydıyla doğrulandı, Brevo'da
`Para Defteri <no-reply@auth.molvess.me>` göndericisi doğrulandı ve özel SMTP
Supabase Auth üzerinde etkinleştirildi. SMTP anahtarı bu depoda tutulmaz.
Canlı kayıt e-postasının teslimatı ve Android dönüş bağlantısı henüz test edilmedi.

## Mevcut Supabase projesi

Supabase Free: 50.000 aylık aktif kullanıcı, 500 MB veritabanı, 1 GB dosya
depolama ve 5 GB dışa trafik; bir hafta kullanılmayan proje duraklatılır.
Ücretsiz pakette günlük yönetilen veritabanı yedeği yoktur.
Kaynak: https://supabase.com/pricing

Supabase'ın varsayılan Auth SMTP servisi yalnızca proje ekibinin adreslerine
posta yollar ve şu an proje genelinde saatte 2 posta sınırı vardır. Dolayısıyla
mevcut e-posta/şifre ekranı dış kullanıcılara doğrulama veya şifre sıfırlama
postası ulaştıramaz. Bu akışları güvenilir biçimde sunmak için özel SMTP gerekir.
Kaynaklar:
https://supabase.com/docs/guides/auth/auth-smtp
https://supabase.com/docs/guides/auth/testing-auth-flows

## Seçenekler

| Seçenek | Ücretsiz sınır / koşul | Bu projedeki iş |
| --- | --- | --- |
| Supabase + Brevo Free SMTP | 300 e-posta/gün. Gönderen alan adının doğrulanması teslimat için önemli; ücretsiz Gmail gönderen adresi güvenilir bir çözüm değildir. | En az kod değişikliği; Brevo hesabı, SMTP anahtarı ve ideal olarak sahip olunan alan adı gerekir. |
| Firebase Auth + Firestore Spark | E-posta doğrulama 1.000/gün, şifre sıfırlama 150/gün; Firestore 1 GiB, 50.000 okuma ve 20.000 yazma/gün. Kart gerektirmeyen Spark paketi. | Supabase kimliği, SQL/RLS ve eşitleme katmanının Firebase güvenlik kuralları ve Firestore işlemleriyle yeniden yazılması gerekir. Yerel SQLite verileri korunabilir. |
| Supabase anonim kullanıcı | E-posta gerekmez. | Yeni cihazda veya oturum kaybından sonra aynı hesaba erişilemez; çevrimiçi yedekten kurtarma hedefini tek başına karşılamaz. |

Kaynaklar:
https://help.brevo.com/hc/en-us/articles/208580669-FAQs-What-are-the-limits-of-the-Free-plan
https://help.brevo.com/hc/en-us/articles/208836149-Create-a-new-sender-From-name-and-From-email
https://firebase.google.com/docs/auth/limits
https://firebase.google.com/docs/firestore/quotas
https://firebase.google.com/docs/projects/billing/firebase-pricing-plans
https://supabase.com/docs/guides/auth/auth-anonymous

Firebase Spark'ta Cloud Storage kullanmak için Blaze (faturalandırma) gerekir.
Fotoğraflar Firestore belgelerinde tutulabilir, fakat belge başına 1 MiB ve
toplam 1 GiB sınırına uyulmalı; sürüm geçmişinde fotoğrafın tekrarlanması kota
tüketir. Firestore'un yönetilen yedek/geri yükleme özelliği ücretsiz kotaya
dahil değildir.
Kaynaklar:
https://firebase.google.com/docs/storage/faqs-storage-changes-announced-sept-2024
https://firebase.google.com/docs/firestore/quotas

Firebase Auth'u Supabase veritabanına doğrudan bağlamak teknik olarak mümkün
olsa da bu projede iyi bir kısa yol değildir: Firebase kimlikleri UUID değildir,
mevcut `owner_id uuid` şeması değişmeli ve JWT'ye `authenticated` rolü eklemek
için ek sunucu tarafı altyapı gerekir.
Kaynak: https://supabase.com/docs/guides/auth/third-party/firebase-auth

## Seçim ve sonraki doğrulama

Supabase + Brevo Free seçildi ve kuruldu. İlk gerçek uygulama kaydında e-posta
doğrulama ile Android dönüş bağlantısını, ardından şifre sıfırlamayı sınayın.
Brevo Transactional > Email > Logs ekranında gönderimin işlendiğini ve alıcı
kutusunda teslim edildiğini ayrı ayrı doğrulayın. Supabase özel SMTP ilk
etkinleştirildiğinde saatlik Auth e-posta sınırı 30'dur; Brevo Free günlük sınırı
300 e-postadır. Bu sınırlar değişebileceği için canlıya açmadan önce panellerde
yeniden kontrol edin.
