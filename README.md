# Çizil

macOS için kişisel çizim uygulaması (Swift / AppKit). Trackpad'i çizim tableti gibi kullanır:
Option basılıyken parmağını kaydırınca imlecin altından çizer.

## Kurulum

```sh
./kur.sh
```

Uygulama derlenir ve `/Applications/Çizil.app` olarak kurulur. Güncellemek için aynı komutu yeniden çalıştırman yeterli.

## Kısayollar

- **Option + parmak**: çiz · **Ctrl** de basılıysa ızgaraya çizer
- İki parmakla dokun: geri al · üç parmakla dokun: yinele
- 1–5 kalemler, E silgi, X vuruş silgisi, V seç, N dürt, K dilimle, I damlalık

## Simge

`swift arac/ikon.swift . && iconutil -c icns build/Cizil.iconset -o Kaynaklar/Cizil.icns`
