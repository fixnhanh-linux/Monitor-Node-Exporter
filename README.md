# Monitor Node Exporter

Giám sát nhanh các máy chủ Linux bằng Node Exporter, Prometheus và Grafana, có sẵn dashboard.

## Bắt đầu nhanh

Cần Docker (kèm plugin compose) trên máy giám sát. Trên Windows, chạy các script bằng Git Bash.

```bash
# 1. Chạy Prometheus + Grafana. Lần đầu script tự tạo .env với mật khẩu ngẫu nhiên.
./scripts/up.sh

# 2. Thêm máy cần giám sát, đồng thời cài Node Exporter lên máy đó qua SSH.
#    --allow-from là IP của máy giám sát (máy đang chạy lệnh này), không phải IP của server.
./scripts/node.sh add web-01 192.168.1.10 --ssh root --allow-from 192.168.1.5
```

Mở `http://localhost:3000`, đăng nhập bằng tài khoản trong `.env`. Máy mới hiện lên sau khoảng 30 giây.

Nếu port 3000 hoặc 9090 đã có ứng dụng khác dùng, đổi `GRAFANA_PORT` / `PROMETHEUS_PORT` trong `.env` rồi chạy lại `up.sh`.

## Sơ đồ ví dụ

Các IP dưới đây chỉ là ví dụ, hãy thay bằng IP thật của bạn.

![Sơ đồ: máy giám sát 192.168.1.5 lấy số liệu từ web-01, web-02 và db-01 qua port 9100](docs/architecture.svg)

Thêm 3 server trong sơ đồ, chạy trên máy giám sát:

```bash
./scripts/node.sh add web-01 192.168.1.10 --group web --ssh root --allow-from 192.168.1.5
./scripts/node.sh add web-02 192.168.1.11 --group web --ssh root --allow-from 192.168.1.5
./scripts/node.sh add db-01  192.168.1.20 --group db  --ssh root --allow-from 192.168.1.5
```

| Từ | Đến | Port cần mở |
|---|---|---|
| Máy của bạn | 192.168.1.5 | 3000 (Grafana) |
| 192.168.1.5 | Từng server | 9100 (Node Exporter) |
| 192.168.1.5 | Từng server | 22 (SSH, chỉ khi dùng `--ssh`) |

## Cài trực tiếp trong console của server

Dùng cách này khi không SSH được từ máy giám sát. Chạy **từng lệnh một**, nhấn Enter sau mỗi lệnh. Nếu không đăng nhập bằng root, thêm `sudo` trước `bash`.

**Bước 1.** Trên server cần giám sát, tải script (không hiện gì là thành công):

```bash
curl -fsSLO https://raw.githubusercontent.com/fixnhanh-linux/Monitor-Node-Exporter/main/scripts/install-node-exporter.sh
```

**Bước 2.** Cài đặt. Thay `IP_MAY_GIAM_SAT` bằng IP thật của máy chạy Grafana và Prometheus:

```bash
bash install-node-exporter.sh --allow-from IP_MAY_GIAM_SAT
```

Khi script hỏi version, nhấn Enter để cài bản mới nhất, hoặc nhập số, ví dụ `1.13.1`. Cài xong sẽ hiện `node_exporter ... is running on port 9100.`

**Bước 3.** Xem IP của server này:

```bash
hostname -I
```

**Bước 4.** Trên máy giám sát, trong thư mục repo, thêm server. Thay tên và IP bằng của bạn:

```bash
./scripts/node.sh add TEN_SERVER IP_SERVER
```

### Lỗi thường gặp

| Thông báo | Nguyên nhân và cách sửa |
|---|---|
| `curl: option --allow-from: is unknown` | Bước 1 và 2 bị dán dính thành một dòng. Chạy lại từng lệnh riêng. |
| `--allow-from must be an IPv4 address or CIDR` | Chưa thay `IP_MAY_GIAM_SAT` bằng IP thật. |
| `run as root, for example with sudo` | Thêm `sudo` trước `bash`. |
| `no active ufw or firewalld` | Đã cài xong, nhưng server không bật firewall. Hãy giới hạn port 9100 ở firewall của nhà cung cấp. |
| `/metrics does not answer from here` | Máy giám sát chưa vào được port 9100. Kiểm tra firewall và IP đã điền ở bước 2. |

### Chọn version, nâng cấp, gỡ

Chọn version mà không cần hỏi (`latest` là bản mới nhất):

```bash
bash install-node-exporter.sh --version 1.13.1 --allow-from IP_MAY_GIAM_SAT
```

Chạy lại lệnh cài để nâng cấp hoặc đổi port. Gỡ Node Exporter:

```bash
bash install-node-exporter.sh --uninstall
```

`node.sh add ... --ssh` cũng nhận `--version`, mặc định là bản mới nhất. Script hỗ trợ Linux có systemd (amd64, arm64, armv7, armv6) và kiểm tra checksum của bản tải về.

## Dùng với Prometheus có sẵn

Dành cho máy đã cài Prometheus bằng systemd và nạp job từ `/etc/prometheus/scrape_configs/*.yml`. Không cần Docker và không chạy `up.sh`. Chạy bằng root, từng lệnh một, trên máy Prometheus.

**Bước 1.** Tải repo (chỉ lần đầu):

```bash
git clone https://github.com/fixnhanh-linux/Monitor-Node-Exporter.git /opt/monitor-node-exporter
```

**Bước 2.** Gắn vào Prometheus (chỉ lần đầu):

```bash
bash /opt/monitor-node-exporter/scripts/attach-prometheus.sh
```

Bước này chỉ kiểm tra và ghi nhớ thư mục cấu hình. `prometheus.yml` và các job cũ không bị sửa.

**Bước 3.** Thêm server. Script sẽ hỏi tên (tự đặt, không dấu cách), IP, port và nhóm:

```bash
bash /opt/monitor-node-exporter/scripts/node.sh add
```

Mỗi server thành một job riêng tên `Node-Exporter-<tên>`, nằm trong `scrape_configs/Node-Exporter-<tên>.yml`. Mỗi lần thêm hoặc bớt, script kiểm tra bằng `promtool` rồi tự reload Prometheus. Nếu cấu hình có lỗi, script hoàn tác và không reload.

Các lệnh khác, gồm cách thêm trong một dòng:

```bash
bash /opt/monitor-node-exporter/scripts/node.sh add TEN_SERVER IP_SERVER --group TEN_NHOM
bash /opt/monitor-node-exporter/scripts/node.sh list
bash /opt/monitor-node-exporter/scripts/node.sh remove TEN_SERVER
```

Trên server được giám sát, `--allow-from` là IP của máy Prometheus này.

**Nâng cấp từ bản dùng chung job `node-exporter-managed`:** chạy hai lệnh sau một lần, các server đã thêm sẽ tự chuyển sang job riêng.

```bash
git -C /opt/monitor-node-exporter pull
```

```bash
bash /opt/monitor-node-exporter/scripts/attach-prometheus.sh
```

## `--allow-from` là gì?

`--allow-from 192.168.1.5` nghĩa là chỉ cho máy có IP `192.168.1.5` truy cập port 9100 của server. Đây là IP của **máy giám sát** (máy chạy Grafana và Prometheus), **không phải** IP của server đang cài.

Cần giới hạn vì Node Exporter không có mật khẩu: ai vào được port 9100 cũng xem được thông tin của server.

| Trường hợp | IP cần điền | Lệnh xem IP, chạy trên máy giám sát |
|---|---|---|
| Cùng mạng nội bộ | IP nội bộ của máy giám sát | `hostname -I` |
| Kết nối qua internet | IP public của máy giám sát | `curl ifconfig.me` |

- Chỉ có tác dụng khi server đang bật ufw hoặc firewalld. Script không tự bật firewall; nếu không có, hãy giới hạn port 9100 ở firewall của nhà cung cấp.
- Script chỉ thêm luật cho phép, không xoá luật cũ. Nếu trước đó port 9100 đã mở cho tất cả, bạn cần tự xoá luật đó.
- Bỏ tuỳ chọn này thì Node Exporter vẫn được cài, nhưng script không đụng tới firewall.

## Quản lý máy

```bash
./scripts/node.sh list
./scripts/node.sh add db-01 10.0.0.7 --port 9200 --group production
./scripts/node.sh remove db-01
```

`remove` chỉ ngừng giám sát: file được đổi tên thành `.yml.removed`, Node Exporter trên máy đó vẫn chạy.

Muốn giám sát chính máy đang chạy Docker (Linux), cài Node Exporter lên nó rồi thêm với địa chỉ `host.docker.internal`. Lệnh `add` có thể cảnh báo không kết nối được vì tên này chỉ dùng được từ trong container.

## Dashboard

Mỗi thư mục con trong `dashboards/` thành một thư mục trong Grafana. Chép file `.json` vào là Grafana tự nạp.

| File | Nội dung |
|---|---|
| `dashboards/node-exporter/overview.json` | Mọi máy: trạng thái, CPU, RAM, ổ đĩa, tải, mạng |
| `dashboards/node-exporter/detail.json` | Chi tiết một máy |

Tải thêm từ grafana.com theo ID, ví dụ Node Exporter Full:

```bash
./scripts/add-dashboard.sh 1860
```

Dashboard nạp từ file không lưu trực tiếp trên giao diện được: hãy xuất JSON rồi ghi đè file trong thư mục.

## Cảnh báo

`prometheus/rules/node.yml` có sẵn 4 luật: máy mất kết nối, CPU trên 90%, RAM trên 90%, ổ đĩa trên 85%. Cảnh báo hiện trên dashboard và trong Prometheus; repo chưa gửi thông báo ra Telegram hay email.

Sau khi sửa luật: `docker compose restart prometheus`.

## Bảo mật

- Node Exporter không có đăng nhập. Luôn giới hạn port 9100 cho riêng IP máy giám sát, bằng `--allow-from` (ufw, firewalld) hoặc firewall của nhà cung cấp.
- Prometheus chỉ nghe trên `127.0.0.1`.
- Grafana nghe trên mọi địa chỉ bằng HTTP. Nếu máy có IP công khai, đặt `GRAFANA_BIND=127.0.0.1` và dùng reverse proxy có HTTPS.
- `.env` và danh sách máy không được đưa vào git.
