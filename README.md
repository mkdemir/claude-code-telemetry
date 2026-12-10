# Claude Code Telemetry → SIEM

[English](README.en.md) | **Türkçe**

![Claude Code Telemetry → SIEM](assets/cover-github.png)

Bu repo, Claude Code kullanımını (prompt'lar, model yanıtları, araç ve komut çağrıları, maliyet, hatalar) SIEM'e aktaran bir referans entegrasyondur. Ürünün **yerleşik OpenTelemetry desteği** ve standart **OpenTelemetry Collector** üzerine kuruludur.

![Çalışma Şeması](assets/calisma-semasi.svg)

```
Claude Code ──OTLP──► OpenTelemetry Collector ──► SIEM
(managed settings)    ├─ isteğe bağlı maskeleme    (syslog RFC5424, HTTP event collector,
                      ├─ etiketleme                 OTLP veya JSON dosya)
                      └─ toplu gönderim
```

## İçerik

| Yol | Açıklama |
|---|---|
| `client/managed-settings.json` | Üretim için kurumsal istemci yapılandırması |
| `client/demo-env.sh` | Yerel demo için ortam değişkenleri |
| `client/otel-headers-helper.example.sh` | Dinamik OTLP kimlik doğrulaması için örnek `otelHeadersHelper` betiği |
| `collector/otelcol-config.yaml` | Üretim Collector şablonu |
| `collector/otelcol-config.demo.yaml` | Yerel demo Collector yapılandırması |
| `collector/docker-compose.yaml` | Collector'ı container olarak çalıştırma |
| `collector/logrotate.conf` | `file/logs` ve `file/metrics` çıktıları için örnek logrotate yapılandırması |
| `tools/syslog_listener.py` | Demo için test SIEM alıcısı (syslog, TCP 5514) |
| `samples/` | Maskelenmiş örnek kayıtlar: düzleştirilmiş görünüm (`otel-events.json`) ve gerçek `file/logs` çıktısı (`otel-logs.jsonl`) |
| `demo.sh` | Uçtan uca demo betiği |

## Hızlı başlangıç

Gereksinimler: Linux veya macOS (amd64/arm64), Python 3, `curl`, Claude Code.

Test edilen sürümler: Claude Code 2.1.337, otelcol-contrib 0.166.0.

```bash
./demo.sh setup     # resmi otelcol-contrib sürümünü indirir ve checksum'ı doğrular
./demo.sh start     # Collector'ı ve test SIEM alıcısını başlatır
./demo.sh prompt    # telemetrisi açık bir Claude Code çağrısı yapar
./demo.sh show      # SIEM'e ulaşan olayları listeler
./demo.sh stop
```

Reddedilen bir işlemi görmek için izin verilmeyen bir komut isteyin:

```bash
./demo.sh prompt "Run 'ls /etc' and reply in one word."
```

<details>
<summary>Betik olmadan manuel çalıştırma</summary>

Üç ayrı terminalde, repo kök dizininden:

```bash
# 1) Test SIEM alıcısı
mkdir -p collector/out && python3 tools/syslog_listener.py collector/out/siem-syslog.log

# 2) Collector
./bin/otelcol-contrib --config collector/otelcol-config.demo.yaml

# 3) Claude Code
source client/demo-env.sh
claude -p "Run 'uname -s' and reply in one word." --allowedTools "Bash(uname:*)"
```

Çıktılar `collector/out/` altına yazılır: `otel-logs.jsonl` (loglar, OTLP/JSON), `otel-metrics.jsonl` (metrikler, OTLP/JSON) ve `siem-syslog.log` (syslog alıcısına ulaşan kayıtlar). Syslog exporter metrik taşımaz; metrikler ayrı dosyaya yazılır. Collector ve alıcı günlükleri `otelcol.log` ile `syslog_listener.log` dosyalarındadır; `./demo.sh start` başlatma hatasında bu dosyaların yolunu gösterir.
</details>

## Toplanan veriler

Her olayda `session.id`, `user.id`, `event.timestamp` ve `event.sequence` bulunur. Claude hesabıyla oturumda `user.email`, `user.account_uuid` ve `organization.id` de gelir; `terminal.type` algılanabildiğinde eklenir. Doğrudan API anahtarı veya bulut sağlayıcı kullanımında yalnızca `user.id` ve `session.id` bulunur. `prompt.id`, bir prompt işlenirken üretilen olayları birbirine bağlar; `auth`, `plugin_loaded`, `mcp_server_connection` gibi prompt öncesi olaylarda bulunmayabilir. `OTEL_RESOURCE_ATTRIBUTES` ile kurumsal etiketler eklenebilir.

| Olay | İçerik |
|---|---|
| `user_prompt` | Prompt uzunluğu; `OTEL_LOG_USER_PROMPTS=1` ise metni |
| `assistant_response` | Yanıt uzunluğu ve model; `OTEL_LOG_ASSISTANT_RESPONSES=1` ise metni |
| `tool_decision` | Araç adı, `accept`/`reject`, karar kaynağı, izin modu |
| `tool_result` | Başarı, süre, hata türü; `OTEL_LOG_TOOL_DETAILS=1` ise tam komut ve parametreler |
| `api_request`, `api_error` | Model, token sayıları, maliyet, süre, HTTP durumu |
| `permission_mode_changed`, `mcp_server_connection`, `auth`, `plugin_loaded`, `hook_execution_start/complete` | Güvenlik ve uyum bağlamı |

Metrikler: `claude_code.session.count`, `claude_code.token.usage`, `claude_code.cost.usage`, `claude_code.lines_of_code.count`, `claude_code.commit.count`, `claude_code.pull_request.count`, `claude_code.code_edit_tool.decision`, `claude_code.active_time.total`.

**İçerik kaydı varsayılan olarak kapalıdır.** İçerik kaydı, olayların yalnızca ölçülerinin değil metninin de kaydedilmesidir: örneğin yalnızca `prompt_length` yerine prompt metni, yalnızca `tool_name` ve `duration_ms` yerine tam komut. Prompt, yanıt ve komut içerikleri yalnızca ilgili `OTEL_LOG_*` değişkenleri açıkça etkinleştirildiğinde kaydedilir. İçeriğe dayalı tespitlerin çoğu (ör. `curl | sh`, prompt'a yapıştırılan gizli bilgiler) bunu gerektirir. İçerik yaklaşık 60 KB'ta kesilir. Extended thinking içeriği hiçbir zaman dışarı aktarılmaz.

> **Not:** Buradaki "varsayılan kapalı" davranışı, `OTEL_LOG_*` değişkenleri hiç tanımlanmadığında geçerlidir. Bu repodaki `client/managed-settings.json` örneği ise içeriğe dayalı tespitlerin çalışabilmesi için içerik kaydını **bilinçli olarak açık** tutar (`OTEL_LOG_USER_PROMPTS`, `OTEL_LOG_ASSISTANT_RESPONSES`, `OTEL_LOG_TOOL_DETAILS` = `1`). Üretimde içerik kaydı istemiyorsanız bu değerleri `0` yapın veya satırları kaldırın.

Tüm alanlar ve olaylar için resmi dokümantasyona bakın: [Monitoring](https://code.claude.com/docs/en/monitoring-usage).

## Üretim dağıtımı

1. **Collector:** `collector/otelcol-config.yaml` dosyasında SIEM hedefini yapılandırın. Ardından Collector'ı çalıştırın; tek düğüm için `docker compose -f collector/docker-compose.yaml up -d` yeterlidir. Bu komut tek bir container başlattığı için yüksek erişilebilirlik sağlamaz; HA gerekiyorsa aynı yapılandırmayla birden fazla Collector replikasını (ör. Kubernetes Deployment/StatefulSet veya birden çok host) bir yük dengeleyici arkasında çalıştırın. Container UID 10001 ile çalışır; bu yüzden `collector/out` dizinini önceden oluşturup bu kullanıcı için yazılabilir yapın. `file/logs` ve `file/metrics` çıktıları yeniden başlatmalarda korunması için `append: true` kullanır; döndürme Collector dışında, `collector/logrotate.conf` örneğindeki gibi `copytruncate` ile yapılmalıdır. Syslog exporter metrik taşımadığı için metrikleri SIEM'e göndermek üzere `otlphttp/metrics` gibi OTLP destekli bir exporter'ı metrics pipeline'ına ekleyin. Şablondaki OTLP alıcılarında TLS ve kimlik doğrulama yoktur; dışarıya açmadan önce ikisini de etkinleştirin (config içindeki yoruma bakın).
2. **İstemci:** `client/managed-settings.json` dosyasındaki endpoint'i güncelleyin ve dosyayı MDM veya GPO ile dağıtın (Linux için `/etc/claude-code/managed-settings.json`). Managed settings kullanıcı tarafından değiştirilemez, proje içindeki ayar dosyaları da OTLP hedefini değiştiremez. Ancak exporter seçicileri managed settings'te sabitlenmemişse bir proje `OTEL_LOGS_EXPORTER=none` gibi bir değerle sinyali kapatabilir; seçicileri de managed settings'te sabitleyin.
3. **Kimlik doğrulama:** Statik başlık için `OTEL_EXPORTER_OTLP_HEADERS` kullanın. Dinamik token gerekiyorsa `client/otel-headers-helper.example.sh` dosyasını örneğin `/usr/local/bin/claude-otel-headers.sh` olarak kurun ve managed settings dosyasına `"otelHeadersHelper": "/usr/local/bin/claude-otel-headers.sh"` satırını ekleyin. Şablon bu satırı içermez; betik token'ı `CLAUDE_OTEL_TOKEN` veya `/etc/claude-code/otel-token` üzerinden okur ve geçerli bir JSON nesnesi döndürür. mTLS de desteklenir.
4. **Doğrulama:** Self-hosted Collector kullanıyorsanız Claude Code içindeki `/status` komutunda Telemetry satırı görünmeyebilir; bu satır yalnızca Enterprise Admin Console'dan gelen collector oturumlarında görünür. Kayıtların Collector ve SIEM'e ulaştığını doğrulayın; sorun gidermek için `claude --debug-file <dosya>` çıktısındaki `[3P telemetry]` hatalarına bakın.

> **Not:** Collector'ın syslog exporter'ı RFC5424 alanlarını log attribute'larından okur. `transform/syslog` işlemcisi olmadan syslog mesajları boş gider. Aynı işlemci resource attribute'larını log attribute'larına kopyalar; böylece `log.source` gibi kaynak etiketleri de mesaja girer.

## Örnek tespit senaryoları

| Senaryo | Koşul |
|---|---|
| Uzaktan betik çalıştırma | `tool_result`, `tool_name=Bash`, `tool_parameters` içinde `curl … \| sh` |
| İzin denetimlerinin kapatılması | `permission_mode_changed`, `to_mode=bypassPermissions` |
| Prompt'ta sır sızıntısı | `user_prompt`, `prompt` veya `prompt_text` içinde anahtar veya private key kalıbı |
| Onaysız MCP sunucusu | `mcp_server_connection`, `status=connected`, `server_name` (`OTEL_LOG_TOOL_DETAILS=1`) izinli listede yok |
| Tekrarlanan reddedilmeler | Aynı oturumda kısa sürede çok sayıda `tool_decision decision=reject` |
| Maliyet anomalisi | Kullanıcı başına günlük `cost_usd` toplamı eşiği aşıyor |

## Güvenlik ve gizlilik

Prompt ve komut içerikleri kaynak kod, gizli bilgi ve kişisel veri barındırabilir. İçerik kaydını etkinleştirmeden önce:

- KVKK/GDPR değerlendirmesi yapın ve kullanıcıları bilgilendirin.
- Saklama süresi, erişim yetkileri ve şifreleme tanımlayın.
- `user.email`, SIEM analistlerinin işlemleri kullanıcıya bağlayabilmesi için açık metin olarak iletilir. Bu alanı veya diğer gereksiz alanları hash'lemek ya da silmek için `collector/otelcol-config.yaml` içindeki yorum satırındaki `attributes/pii` işlemcisini etkinleştirin. `hash` işlemi tuzsuz SHA-256'dır: e-posta adresini bilen ya da tahmin eden biri onu hash'iyle eşleştirebilir. Gerçek anonimleştirme gerekiyorsa `delete` kullanın.

## Kaynaklar

- [Claude Code: Monitoring](https://code.claude.com/docs/en/monitoring-usage)
- [Claude Code: Settings](https://code.claude.com/docs/en/settings)
- [anthropics/claude-code-monitoring-guide](https://github.com/anthropics/claude-code-monitoring-guide)
- [OpenTelemetry Collector](https://opentelemetry.io/docs/collector/)

## Lisans

[MIT](LICENSE)
