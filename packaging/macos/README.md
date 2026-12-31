# HompCord для macOS

Універсальний застосунок складається з двох збірок Rust для Apple Silicon та Intel. На Mac з Xcode, CMake та Rust 1.98+ виконайте з кореня чистого клону

```sh
rustup target add aarch64-apple-darwin x86_64-apple-darwin
export MACOSX_DEPLOYMENT_TARGET=11.0
cargo fetch --locked --target aarch64-apple-darwin
python3 packaging/macos/ci-resources.py
cargo build --release --locked -p hompcord --target aarch64-apple-darwin
cargo build --release --locked -p hompcord --target x86_64-apple-darwin
sh packaging/macos/package.sh
```

Сценарій підготовки ресурсів використовує Lucide, Ubuntu Light та Hack. Файли ліцензій додаються до пакета. Застосунок підписаний локально без нотаризації Apple.

На чистому тестовому Mac команда `sh packaging/macos/smoke-test.sh` перевіряє архітектури, підпис і два запуски без входу. Цей тест не перевіряє обліковий запис, мікрофон чи трансляції.
