# FMCG Sales Analytics

Project phân tích FMCG theo quy trình SQL Server nguồn chỉ đọc → SQL Server local (`raw` → `staging` → `mart`) → Power BI. Snapshot hiện được nạp thẳng vào `raw`, không dùng Parquet.

## Yêu cầu cài đặt

| Thành phần | Yêu cầu |
| --- | --- |
| SQL Server | SQL Server Developer cài local, default instance, Windows Authentication. Ghi lại phiên bản thực tế sau khi cài. |
| Quyền local | Tài khoản Windows đang chạy project cần quyền sysadmin trên SQL Server local. |
| ODBC | Microsoft ODBC Driver 18 for SQL Server. |
| Python | Python 3.11 hoặc mới hơn. Ghi lại phiên bản thực tế bằng `python --version`. |

## Thiết lập lần đầu

1. Cài SQL Server Developer qua Basic hoặc Custom, chọn default instance và Windows Authentication.
2. Sao chép `.env.example` thành `.env`. Điền `SRC_USER` và `SRC_PWD` được cấp cho nguồn; giữ `DST_HOST=.` và `DST_DB=fmcg` cho SQL Server local dùng Windows Authentication.
3. Tạo virtual environment rồi cài `pip install -r requirements.txt`.
4. Chạy `python scripts/profile_source.py --phase A --snapshot-id <snapshot_id>`.
5. Đối chiếu `source_database_collation` trong `docs/source_schema/<snapshot_id>.json` với giá trị đã điền ở `@source_collation` trong `sql/00_schemas.sql`.
6. Chạy `sql/00_schemas.sql` trong SSMS khi đã kết nối `.` bằng Windows Authentication. Có thể dùng `sqlcmd -S . -E -C -b -i .\sql\00_schemas.sql`.
7. Chạy lại `python scripts/profile_source.py --snapshot-id <snapshot_id>` để ghi catalog vào `audit` trên SQL Server local.
8. Sinh DDL bảng raw bằng `python scripts/create_raw_tables.py --snapshot-id <snapshot_id>`.
9. Rà `sql/01_raw.sql`, rồi chạy `sqlcmd -S . -E -C -b -i .\sql\01_raw.sql` để tạo bảy bảng raw trống.

10. Chạy `python scripts\extract_load.py --dry-run --replace`, kiểm tra kế hoạch rồi chạy `python scripts\extract_load.py --replace` để nạp snapshot đầy đủ vào `raw`.
11. Chạy migration E5: `sqlcmd -S . -E -C -b -i .\sql\02_audit_reconcile.sql`.
12. Chạy `python scripts\reconcile.py`. Mã thoát `0` nghĩa là mọi chỉ số khớp; `1` là có chỉ số lệch; `2` là lỗi tiền điều kiện hoặc kết nối.

## Đối chiếu E5

`reconcile.py` chỉ đọc nguồn và `raw`; thao tác ghi duy nhất là thêm một dòng cho mỗi chỉ số vào `audit.load_audit`. Với mỗi bảng, script sinh cùng một truy vấn tổng hợp từ catalog ở hai phía, gồm số dòng, số giá trị không NULL, MIN/MAX và tổng hoặc tổng độ dài phù hợp với kiểu cột. Vì vậy nó phát hiện thiếu dòng, NULL bị đổi, số bị đổi, chuỗi bị cắt và ngày giờ bị đổi.

Chạy `python scripts\reconcile.py --tables sales --deep` khi cần kiểm tra chặt hơn cho `sales`. Chế độ này so `CHECKSUM_AGG(CHECKSUM(...))` và tổng checksum có trọng số theo `sales_id` cho từng dải; `--drill` sẽ in các dải bị lệch. Đây là kiểm tra chẩn đoán có xác suất va chạm và có thể chịu ảnh hưởng bởi phiên bản SQL Server, nên checksum lệch cần được điều tra trước khi kết luận dữ liệu sai.

Đối chiếu tổng hợp không chứng minh từng dòng giống hệt nhau: hai giá trị bị tráo giữa các dòng có thể giữ nguyên COUNT, SUM, MIN và MAX. `--deep` giảm rủi ro đó cho `sales`, nhưng không thay thế so sánh từng dòng. Đối chiếu chỉ chứng minh bản sao khớp nguồn tại thời điểm chạy; nó không đánh giá tính đúng đắn nghiệp vụ của bản thân nguồn.

## Khả năng chạy lại

Project dùng SQL Server Developer cài trực tiếp trên Windows. Người khác cần cài cùng các thành phần và chạy lại các script theo hướng dẫn này. Các script, schema contract và audit được giữ trong project để tái tạo pipeline và kiểm tra kết quả.

Không commit `.env`, nội dung `data/` hoặc `logs/`.
