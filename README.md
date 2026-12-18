ML-DSA (CRYSTALS-Dilithium) Hardware Accelerator on FPGA
Bộ tăng tốc phần cứng chữ ký số hậu lượng tử ML-DSA (NIST FIPS 204 / CRYSTALS-Dilithium) viết bằng Verilog HDL, thiết kế hướng tới FPGA Intel Cyclone IV E (EP4CE115F29C7 — kit DE2-115), tổng hợp bằng Quartus Prime 25.1 Lite Edition và kiểm chứng bit-exact trên QuestaSim kết hợp Python.

1. Kiến trúc hệ thống hiện tại (keygen_top)
Thiết kế áp dụng mô hình tách đôi Ctrl (FSM) + Datapath với hai cụm xử lý nối tiếp cho cấp độ bảo mật ML-DSA-44 (k = 4, l = 4, eta = 2, d = 13, q = 8.380.417):
t_compute_engine: Tích hợp 2 lõi keccak_top v2 (64-bit streaming) chạy song song (SHAKE-256 sinh hạt giống và lấy mẫu s1, s2; SHAKE-128 mở rộng ma trận A qua Ping-Pong 2 bank BRAM để giấu độ trễ) cùng 1 lõi butterfly_alu v3 (pipeline 2 chu kỳ/bướm) dùng chung cho NTT, MAC và INTT.
key_pack_engine: Tách hệ số t qua mạch tổ hợp Power2Round (d = 13), đóng gói luồng pk (1.312 B / 164 words) và sk (2.560 B / 320 words) 64-bit, đồng thời mượn lại lõi SHAKE-256 để băm tr (64 B) song song với quá trình đóng gói.
Cấu trúc tệp chính
File
Vai trò
dilithium_params.vh
Định nghĩa tham số ML-DSA-44 (FIPS 204), kích thước khóa và mã ALU/Keccak
keccak_*
Lõi băm Keccak-f[1600] v2 (bus 64-bit, 24 chu kỳ/hoán vị)
butterfly_alu.v, poly_bram_dp.v
Khối số học NTT/MAC/INTT (2 chu kỳ/bướm), ROM zetas và BRAM cổng kép
t_compute_*.v, key_pack_*.v
Hai cụm Ctrl + Datapath tính t = A·s1 + s2 và đóng gói pk/sk
keygen_top.v
Module đỉnh kết nối hoàn chỉnh pha KeyGen
tb_keygen_top.v, verify_keygen.py
Testbench hệ thống và script đối chiếu bit-exact chuẩn FIPS 204

2. Hiện trạng triển khai: Pha KeyGen (Bản hiện tại)
Dự án đã hoàn thiện và kiểm chứng trọn vẹn pha tạo khóa (KeyGen) trên EP4CE115F29C7:
Độ chính xác: 14/14 testcases PASS bit-exact 100% theo chuẩn NIST FIPS 204 (PK & SK khớp từng bit, 0 lỗi giao thức, vượt qua bài test mid-reset).
Tài nguyên phần cứng (EP4CE115):
Logic Elements: 21.559 / 114.480 LEs (19%) (tổ hợp: 15.784, FF thuần: 710, kết hợp: 5.065)
Registers: 5.775 FFs (5%) · Block Memory: 19 / 432 M9Ks (4%) · DSP 9-bit: 57 / 532 (11%)
I/O Pins: 407 / 529 (77% — do xuất thẳng bus zeta và pk/sk 64-bit ra chân top)
Tốc độ & Hiệu năng:
Số chu kỳ: Trung bình 28.872 cycles (Min = 28.842, Max = 28.906 — jitter ±0,11%)
Tần số tối đa (Fmax): 41,12 MHz (24,32 ns/chu kỳ)
Thời gian thực thi: 702,14 µs (~1.424 ops/s, băng thông khóa 44,12 Mbps, AT = 15.137,44 LE·ms)
Công suất & Năng lượng (PowerPlay Power Analyzer — Confidence: Low):
Công suất nhiệt: Tổng 398,27 mW (Core: 246,08 mW gồm 144,96 mW Dynamic + 101,12 mW Static; I/O: 152,18 mW)
Năng lượng tiêu thụ: 279,64 µJ / KeyGen (Core: 172,78 µJ), tích năng lượng–độ trễ EDP = 196,35 µJ·ms
Chạy mô phỏng nhanh (QuestaSim)
vlog dilithium_params.vh keccak_defs.vh keccak_round.v keccak_datapath.v keccak_ctrl.v keccak_top.v \
     poly_bram_dp.v butterfly_alu.v t_compute_ctrl.v t_compute_datapath.v t_compute_engine.v \
     key_pack_ctrl.v key_pack_datapath.v key_pack_engine.v keygen_top.v tb_keygen_top.v
vsim -c work.tb_keygen_top -do "run -all; quit -f"

3. Lộ trình phát triển giai đoạn tới
Tối ưu xung nhịp & tinh gọn tài nguyên (Ngắn hạn):
Chèn thêm tầng pipeline tại đường găng trong ntt_mod_arith.v (tách tầng MONT2 / nhánh INTT) để đưa Fmax vượt ngưỡng 50 MHz của kit DE2-115.
Tỉa bỏ các chế độ SHA-3/Keccak không dùng trong keccak_top (chỉ giữ SHAKE-128 và SHAKE-256) để giảm diện tích LEs.
Xuất tệp chuyển mạch .vcd từ QuestaSim để phân tích công suất ở mức High Confidence.
Hoàn thiện pha Sign và Verify (Trung hạn):
Tái sử dụng 100% hai lõi keccak_top, butterfly_alu và các bank BRAM hiện có; bổ sung SampleY, SampleInBall, Decompose, MakeHint/UseHint và FSM điều phối vòng lặp từ chối của pha Sign.
Bọc giao tiếp ngoại vi chuẩn (UART / Avalon-MM / AXI-Stream) để thu gọn số chân I/O và nạp chạy thử nghiệm trên board thực tế DE2-115.
Mở rộng cấp độ bảo mật & tăng tốc song song (Dài hạn):
Hỗ trợ đầy đủ cả 3 cấp độ chuẩn FIPS 204 (ML-DSA-44, ML-DSA-65, ML-DSA-87).
Cân nhắc nhân bản butterfly_alu (2 bộ bướm hoặc mảng 2×2) nếu hướng tới bài toán thông lượng cao.
