# ML-DSA (CRYSTALS-Dilithium) Hardware Accelerator trên FPGA

**Bộ tăng tốc phần cứng chữ ký số hậu lượng tử ML-DSA (NIST FIPS 204 / CRYSTALS-Dilithium)** được thiết kế bằng Verilog HDL, hướng tới FPGA Intel Cyclone IV E (`EP4CE115F29C7`) trên kit DE2-115.

| Hạng mục | Công nghệ |
|:---|:---|
| Ngôn ngữ mô tả phần cứng | Verilog HDL |
| FPGA mục tiêu | Intel Cyclone IV E — EP4CE115F29C7 |
| Bo mạch | DE2-115 |
| Tổng hợp phần cứng | Quartus Prime 25.1 Lite Edition |
| Mô phỏng | QuestaSim |
| Kiểm chứng | Python — đối chiếu bit-exact |

---

## 1. Kiến trúc hệ thống hiện tại — KeyGen

Thiết kế áp dụng mô hình tách đôi **Control (FSM) + Datapath**, với hai cụm xử lý nối tiếp dành cho cấp độ bảo mật **ML-DSA-44**.

| Tham số | Giá trị |
|:---|---:|
| Cấp độ bảo mật | ML-DSA-44 |
| `k` | 4 |
| `l` | 4 |
| `eta` | 2 |
| `d` | 13 |
| `q` | 8.380.417 |

### 1.1. `t_compute_engine` — Cụm tính toán

Tích hợp hai cụm xử lý chính:

- **2 lõi `keccak_top` v2:** Keccak 64-bit streaming chạy song song:
  - SHAKE-256: Sinh hạt giống và lấy mẫu `s1`, `s2`.
  - SHAKE-128: Mở rộng ma trận `A` thông qua cơ chế Ping-Pong 2 bank BRAM nhằm che giấu độ trễ.
- **1 lõi `butterfly_alu` v3:** Lõi số học dùng chung cho NTT, MAC và INTT, với pipeline 2 chu kỳ/bướm.

### 1.2. `key_pack_engine` — Cụm đóng gói khóa

- Tách hệ số `t` thông qua mạch tổ hợp **Power2Round (`d = 13`)**.
- Đóng gói luồng Public Key (PK) và Secret Key (SK) theo giao tiếp 64-bit:
  - **PK:** 1.312 bytes / 164 words.
  - **SK:** 2.560 bytes / 320 words.
- Tái sử dụng lõi SHAKE-256 để tính toán `tr` (64 bytes) song song với quá trình đóng gói khóa.

### 1.3. Các tệp mã nguồn chính

| Tệp | Chức năng |
|:---|:---|
| `dilithium_params.vh` | Định nghĩa tham số ML-DSA-44 theo FIPS 204, kích thước khóa và mã ALU/Keccak. |
| `keccak_*` | Lõi Keccak-f[1600] v2, bus 64-bit, 24 chu kỳ/hoán vị. |
| `butterfly_alu.v` | Khối tính toán số học NTT/MAC/INTT. |
| `poly_bram_dp.v` | BRAM cổng kép lưu trữ polynomial. |
| `t_compute_*.v` | Hai khối Control và Datapath thực hiện phép tính `t = A·s1 + s2`. |
| `key_pack_*.v` | Hai khối Control và Datapath thực hiện đóng gói PK/SK. |
| `keygen_top.v` | Module đỉnh kết nối hoàn chỉnh pha KeyGen. |
| `tb_keygen_top.v` | Testbench kiểm chứng ở cấp độ hệ thống. |
| `verify_keygen.py` | Script Python đối chiếu bit-exact theo FIPS 204. |

---

## 2. Hiện trạng triển khai — KeyGen

Pha **Key Generation (KeyGen)** đã được triển khai và kiểm chứng hoàn chỉnh trên FPGA EP4CE115F29C7.

### 2.1. Kết quả kiểm chứng chức năng

| Chỉ số | Kết quả |
|:---|---:|
| Tổng số testcases | 14 |
| Số testcase thành công | **14/14** |
| Số testcase thất bại | 0 |
| Độ chính xác bit-exact | **100%** |
| Lỗi giao thức | 0 |
| Kiểm thử mid-reset | PASS |

**Kết luận:** PK và SK khớp từng bit với kết quả tham chiếu theo NIST FIPS 204.

### 2.2. Tài nguyên phần cứng

<text></text>
**Thiết bị mục tiêu:** Intel Cyclone IV E — EP4CE115F29C7

| Tài nguyên | Đã sử dụng | Tổng khả dụng | Mức sử dụng |
|:---|---:|---:|---:|
| Logic Elements (LEs) | 21.559 | 114.480 | 19% |
| Registers (FFs) | 5.775 | — | 5% |
| Block Memory (M9K) | 19 | 432 | 4% |
| DSP 9-bit | 57 | 532 | 11% |
| I/O Pins | 407 | 529 | 77% |

**Phân bổ Logic Elements:**

| Loại tài nguyên | Số lượng |
|:---|---:|
| Tổ hợp | 15.784 |
| FF thuần | 710 |
| Kết hợp | 5.065 |
| **Tổng cộng** | **21.559** |

> Mức sử dụng I/O tương đối cao do thiết kế hiện tại xuất trực tiếp bus zeta và PK/SK 64-bit ra các chân top-level.

### 2.3. Tốc độ và hiệu năng

| Chỉ số | Kết quả |
|:---|---:|
| Số chu kỳ trung bình | 28.872 cycles |
| Số chu kỳ tối thiểu | 28.842 cycles |
| Số chu kỳ tối đa | 28.906 cycles |
| Độ dao động độ trễ | ±0,11% |
| Tần số tối đa (Fmax) | **41,12 MHz** |
| Chu kỳ xung nhịp | 24,32 ns |
| Thời gian thực thi | 702,14 µs |
| Thông lượng | ~1.424 ops/s |
| Băng thông khóa | 44,12 Mbps |
| Tích diện tích – thời gian (AT) | 15.137,44 LE·ms |

### 2.4. Công suất và năng lượng

Kết quả từ **Quartus PowerPlay Power Analyzer**.

> Mức độ tin cậy: Low — cần cải thiện bằng switching activity thu được từ mô phỏng.

| Chỉ số | Tổng | Core | I/O |
|:---|---:|---:|---:|
| Công suất | 398,27 mW | 246,08 mW | 152,18 mW |
| Năng lượng / KeyGen | 279,64 µJ | 172,78 µJ | — |

**Phân bổ công suất Core:**

| Thành phần | Công suất |
|:---|---:|
| Dynamic Power | 144,96 mW |
| Static Power | 101,12 mW |
| **Tổng công suất Core** | **246,08 mW** |

**Energy-Delay Product (EDP):**

`196,35 µJ·ms`

### 2.5. Chạy mô phỏng bằng QuestaSim

Biên dịch và chạy testbench cấp hệ thống:

```bash
vlog dilithium_params.vh keccak_defs.vh \
     keccak_round.v keccak_datapath.v \
     keccak_ctrl.v keccak_top.v \
     poly_bram_dp.v butterfly_alu.v \
     t_compute_ctrl.v t_compute_datapath.v \
     t_compute_engine.v \
     key_pack_ctrl.v key_pack_datapath.v \
     key_pack_engine.v keygen_top.v \
     tb_keygen_top.v

vsim -c work.tb_keygen_top \
     -do "run -all; quit -f"
```

---

## 3. Lộ trình phát triển

### Giai đoạn 1 — Tối ưu xung nhịp và tinh gọn tài nguyên

*Ngắn hạn*

- [ ] Tối ưu các đường găng trong `ntt_mod_arith.v`.
- [ ] Chèn thêm tầng pipeline, tập trung vào tầng MONT2 và nhánh INTT.
- [ ] Đưa Fmax vượt ngưỡng **50 MHz** trên kit DE2-115.
- [ ] Loại bỏ các chế độ SHA-3/Keccak không sử dụng, chỉ giữ SHAKE-128 và SHAKE-256.
- [ ] Xuất tệp switching activity `.vcd` từ QuestaSim.
- [ ] Phân tích lại công suất với dữ liệu switching activity có độ tin cậy cao hơn.

### Giai đoạn 2 — Hoàn thiện pha Sign và Verify

*Trung hạn*

Tái sử dụng các lõi phần cứng và tài nguyên bộ nhớ hiện có:

- `keccak_top` — 2 lõi.
- `butterfly_alu` — lõi số học dùng chung.
- Các bank BRAM lưu trữ polynomial hiện có.

Bổ sung các phép toán phục vụ ML-DSA:

- [ ] `SampleY`
- [ ] `SampleInBall`
- [ ] `Decompose`
- [ ] `MakeHint`
- [ ] `UseHint`
- [ ] FSM điều phối pha Sign, bao gồm vòng lặp từ chối (rejection sampling).
- [ ] Datapath và Control cho pha Verify.

**Tích hợp giao tiếp ngoại vi:**

- [ ] UART
- [ ] Avalon-MM
- [ ] AXI-Stream

Mục tiêu là thu gọn số chân I/O và cho phép triển khai, thử nghiệm thực tế trên kit DE2-115.

### Giai đoạn 3 — Mở rộng cấp độ bảo mật và tăng tốc song song

*Dài hạn*

- [ ] Hỗ trợ đầy đủ cả ba cấp độ bảo mật theo NIST FIPS 204:
  - ML-DSA-44
  - ML-DSA-65
  - ML-DSA-87
- [ ] Đánh giá phương án nhân bản lõi `butterfly_alu` nhằm tăng thông lượng tính toán.
- [ ] Cân nhắc kiến trúc mảng xử lý butterfly 2 × 2 cho các ứng dụng yêu cầu thông lượng cao.

---

## 4. Mục tiêu dự án

Phát triển một bộ tăng tốc phần cứng chữ ký số hậu lượng tử **ML-DSA (FIPS 204)** trên FPGA, có hiệu quả sử dụng tài nguyên và khả năng kiểm chứng bit-exact.

Dự án hướng tới việc phát triển từ pha KeyGen đã được kiểm chứng hoàn chỉnh thành kiến trúc đầy đủ gồm **KeyGen, Sign và Verify** trên nền tảng Intel Cyclone IV E.

Các trọng tâm kỹ thuật:

- Thiết kế kiến trúc phần cứng cho thuật toán mật mã.
- Thiết kế RTL theo hướng module hóa.
- Tái sử dụng tài nguyên phần cứng và tối ưu datapath.
- Tối ưu timing và tài nguyên FPGA.
- Kiểm chứng bit-exact với mô hình tham chiếu Python.
