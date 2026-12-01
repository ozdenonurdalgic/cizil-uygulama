# macOS için trackpad'le birebir çizim uygulaması

Benim için yerel çalışan bir macOS çizim uygulaması yap. Yalnız ben kullanacağım. Geliştirici değilim; uygulamayı Finder'dan çift tıklayarak açabilmeliyim. Arayüz Türkçe olsun.

## Asıl fikir: trackpad mutlak çizim tableti gibi çalışsın

Normalde trackpad imleci göreli hareket ettirir (izleme hızı + ivme), bu yüzden parmağın kat ettiği mesafe ekrandaki çizgiyle örtüşmez. Bu uygulamada öyle olmayacak:

- Trackpad yüzeyi, kanvas üzerindeki bir **hedef çerçeveye birebir** eşlenir. Parmağı trackpad'in sol üst köşesine koyunca kalem çerçevenin sol üst köşesine gelir; parmağın trackpad üzerindeki mesafesi çerçeve içinde orantılı mesafeye karşılık gelir. İvme yok, hız etkisi yok.
- Teknik yol: AppKit `NSView` üzerinde `allowedTouchTypes = [.indirect]`, `touchesBegan/Moved/Ended/Cancelled(with:)` ve `NSTouch.normalizedPosition` (0–1 aralığı, y ekseni ters). Mutlak koordinatı buradan al; imleç konumunu kullanma.
- **Option (⌥) basılı tutulunca seçili araç etkin olur**, bırakınca vuruş biter. (`flagsChanged` ile izle.) Option basılı değilken trackpad normal davranır: imleç, kaydırma, yakınlaştırma.
- Option basılıyken imleç ekranda kaymasın: `CGAssociateMouseAndMouseCursorPosition(false)` ile ayır, bırakınca geri bağla; imleci gizle.
- Option'a basmadan da parmak trackpad'e değdiğinde kanvasta kalemin nereye düşeceğini gösteren **yarı saydam bir nokta** görünsün (önizleme). Böylece çizmeye başlamadan yeri ayarlayabilirim.
- Hedef çerçeve kanvas üzerinde ince bir dikdörtgen olarak görünür; en-boy oranı trackpad'in gerçek oranıyla aynıdır. Çerçeve sürüklenerek taşınabilir ve boyutu değiştirilebilir. Kanvası kaydırıp yakınlaştırınca çerçeve ekranda sabit kalır (yani küçük ayrıntı için yakınlaştırınca trackpad daha küçük bir alanı kapsar). Bir seçenekle "çerçeve = tüm pencere" de yapılabilsin.
- Birden fazla parmak değerse çizimde yalnız ilk parmağı kullan; avuç/başparmak temasını yok saymaya çalış (çok büyük ya da kenarda duran temaslar).
- Basınç: Force Touch trackpad'in `pressure` değeri yalnız tıklama sırasında geliyor; bunu destekle ama ana yol basınçsız olsun. Basınç yoksa çizgi kalınlığını hıza göre hafif değiştiren bir seçenek olsun (kapatılabilir).
- Ayarlar: titreşim yumuşatma (smoothing) düzeyi, trackpad kenar payı (trackpad'in kenarlarındaki birkaç milimetreyi ölü bölge yapma), x/y ölçek ince ayarı.

## Özellikler: iPad'deki Concepts uygulamasının özellik setini referans al

Concepts'in özelliklerini işlev olarak takip et; adını, simgesini ve görsel kimliğini kopyalama, uygulamaya kendi adını ver. Hepsini bir anda değil, aşağıdaki aşamalarla yap.

**Kanvas ve vuruşlar**
- Sonsuz kanvas; iki parmakla kaydırma, kıstırarak yakınlaştırma (çok yüksek yakınlaştırma), döndürme isteğe bağlı.
- Tüm vuruşlar vektör olarak saklanır (noktalar + kalınlık + araç + renk); yakınlaştırınca bulanıklaşmaz.
- Arka plan: düz, nokta ızgara, kare ızgara, izometrik ızgara, perspektif ızgaraları (1, 2, 3 kaçış noktası). Izgara boyutu ve rengi ayarlanır.

**Araçlar** (her biri ayrı ayar hafızasıyla: kalınlık, saydamlık, yumuşatma)
- Kalem (ince teknik kalem), kurşun kalem (dokulu), keçeli kalem, fırça, hava fırçası, silgi (vuruş silgisi ve piksel gibi kısmi silgi).
- Araç seçimi için ekranın kenarında düzenlenebilir bir araç çubuğu; sık kullanılan araç ön ayarları (kaydedilebilir).
- Klavye kısayolları ile araç değiştirme.

**Hassasiyet**
- Şekil kılavuzları: düz çizgi, yay, daire, elips, dikdörtgen, eğri. Kılavuz açıkken vuruş kılavuza oturur.
- Canlı şekil tanıma: çizip bir an beklenince çizgi/daire/dikdörtgene dönüşür (kapatılabilir).
- Izgaraya ve diğer vuruşların uçlarına yapışma (snap).
- Ölçü ve ölçek: gerçek birimlerle (mm, cm, m) ölçek tanımla, çizilen çizgilerin uzunluğu gösterilsin.

**Düzenleme**
- Seç: tıklayarak, kement (lasso) ile; seçimi taşı, döndür, ölçekle, aynala, çoğalt, sil.
- Dürt (nudge): bir vuruşun bir bölümünü sürükleyerek esnekçe bükmek.
- Dilimle (slice): vuruşu kesişim noktalarından bölmek; böylece fazla uçlar silinebilir.
- Seçili vuruşların rengini, kalınlığını, aracını sonradan değiştirmek.
- Seçimi araç, renk veya katmana göre yapma ("bu renkteki her şeyi seç").

**Katmanlar**
- Sınırsız katman; görünürlük, kilit, saydamlık, ad, sıralama.
- İsteğe bağlı: her araç kendi katmanına otomatik gitsin.

**Renk**
- Renk tekerleği (HSB) ve RGB/HEX girişi; damlalık; kaydedilebilir paletler; son kullanılan renkler.

**Geri alma**
- Sınırsız geri al / yinele; geçmişi bir kaydırıcıyla ileri geri gezebilme.
- Trackpad'de iki parmakla dokunma = geri al, üç parmakla dokunma = yinele (Option basılı değilken).

**Dosya**
- Kendi belge biçimi (çizimler vektör olarak, kayıpsız). Otomatik kaydetme.
- Görsel içe aktarma (PNG/JPG/PDF'i ayrı katmana referans olarak).
- Dışa aktarma: PNG (şeffaf arka plan seçeneği), JPG, PDF ve SVG (vektör).
- Açılışta belge galerisi (son çizimler küçük resimleriyle).

## Teknik tercihler
- Swift, AppKit (çizim görünümü `NSView` olmalı; dokunma olayları için gerekli). Ayar panelleri SwiftUI olabilir.
- Çizim: Core Graphics ile başla; binlerce vuruşta yavaşlarsa döşeme (tile) önbelleği veya Metal'e geç. Aktif vuruş anında, gecikmesiz görünmeli.
- Önce bilgisayarda Xcode kurulu mu kontrol et. Yalnız Command Line Tools varsa Swift Package ile derle ve bir betikle `.app` paketi oluştur. Sonuçta `~/Applications` içine kurulan, çift tıklayınca açılan bir uygulama istiyorum; nasıl güncelleneceğini (hangi betiği çalıştıracağımı) bana tek cümleyle söyle.
- İmzalama/notarization gerekmiyor; kendi bilgisayarımda yerel imza (ad-hoc) yeterli. Gatekeeper uyarısı çıkarsa nasıl açacağımı söyle.

## Çalışma sırası
1. **Önce yalnız trackpad eşlemesini kanıtla:** boş bir pencere, hedef çerçeve, parmak önizleme noktası, Option basılıyken tek bir kalemle çizim. Bunu bana denettir, "parmak mesafesi = çizgi mesafesi" hissini onaylamadan ilerleme.
2. Sonsuz kanvas, kaydırma/yakınlaştırma, geri al, kaydet/aç, PNG dışa aktarma.
3. Araçlar, renk, katmanlar.
4. Hassasiyet araçları (kılavuzlar, ızgaralar, yapışma, ölçü).
5. Düzenleme (seç, dürt, dilimle), SVG/PDF dışa aktarma, belge galerisi.

Her aşamanın sonunda bana neyi nasıl deneyeceğimi kısa maddelerle söyle. Teknik ayrıntı yerine ne gördüğümü anlat; ton sade ve yetişkine göre olsun.
