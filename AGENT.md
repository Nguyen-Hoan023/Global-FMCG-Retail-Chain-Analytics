# AGENT.md — FMCG Sales snapshot và phân tích

## Mục tiêu

Nạp một snapshot đầy đủ từ SQL Server nguồn chỉ đọc vào SQL Server local, giữ nguyên dữ liệu trong `raw`, đối chiếu nguồn với đích, rồi dùng bản local để phân tích và xây mart cho Power BI.

Nguồn có schema `fmcg_sales` với bảy bảng: `sales`, `categories`, `cities`, `countries`, `customers`, `employees`, `products`. `sales` có khóa chính `sales_id` và khoảng 6,8 triệu dòng theo mô tả dataset; số liệu thực tế phải lấy từ lần nạp.

```text
SQL Server nguồn (chỉ đọc)
        → Python / pyodbc, nạp theo lô
        → SQL Server local: raw → staging → mart → Power BI
                    └──── audit.load_audit
```

## Sáu quy tắc bắt buộc

1. **Bảo vệ nguồn:** chỉ chạy `SELECT` và truy vấn metadata được cấp quyền. Không DDL/DML, không `NOLOCK`, không chạy truy vấn toàn bảng `sales` không giới hạn. Dùng khóa `sales_id` để lấy lô theo thứ tự xác định.
2. **Giữ nguyên raw:** tên cột, kiểu dữ liệu và giá trị payload theo catalog nguồn. Chỉ thêm `_loaded_at` theo UTC. Không lọc, sửa NULL, loại trùng, chuẩn hóa hay tính KPI ở bước extract.
3. **Nạp có kiểm soát:** dùng batch cấu hình được, transaction ở đích theo lô và retry giới hạn. Không ghi đè snapshot đã có nếu không có tùy chọn replace rõ ràng.
4. **Chỉ chấp nhận dữ liệu đã đối chiếu:** so sánh số dòng, khóa, khoảng ngày, tổng số học và số giá trị không NULL. Ghi kết quả vào `audit.load_audit`; lệch thì dừng trước staging/mart.
5. **Giữ bí mật và dữ liệu cục bộ:** credential chỉ ở `.env`; không commit `.env`, dữ liệu nguồn, log chứa dữ liệu, hay file backup `.bak`.
6. **Mô tả trung thực:** đây là project phân tích bộ dữ liệu thực hành của Xóm Data; không gọi nó là hệ thống production hay dữ liệu khách hàng production.

## Cấu hình và xác thực

- Nguồn dùng SQL Server Authentication; thông tin `SRC_USER` và `SRC_PWD` nằm trong `.env` trên máy chạy project.
- Đích là default instance local, Windows Authentication: `DST_HOST=.` và `DST_DB=fmcg`. Không cấu hình user/password cho đích.
- Không cần Docker, SQL Server Browser, TCP/IP hoặc mở firewall khi Python và SQL Server chạy cùng máy.
- Cài SQL Server Developer, ODBC Driver 18 for SQL Server và Python 3.11 trở lên.

## Quy trình

1. Chạy `profile_source.py --phase A` để ghi catalog, khóa và collation nguồn.
2. Chạy `sql/00_schemas.sql` trên local sau khi xác nhận collation khớp nguồn.
3. Chạy profile đầy đủ để lưu catalog vào `audit` local.
4. Sinh `sql/01_raw.sql` bằng `create_raw_tables.py` từ catalog đã chụp, sau đó tạo bảy bảng raw trên local.
5. Trích xuất sáu bảng nhỏ và `sales` theo lô khóa tăng dần; nạp bằng `pyodbc` và `fast_executemany`.
6. Đối chiếu nguồn và raw; chỉ đánh dấu snapshot thành công khi cả bảy bảng khớp.
7. Tạo backup local sau khi đối chiếu xong. Tiếp tục phân tích chất lượng, staging, mart và Power BI từ dữ liệu local.

## Ngoài phạm vi snapshot này

Không triển khai CDC, incremental theo lịch, Airflow, Docker, lưu file Parquet, làm sạch ở raw, star schema trước khi kiểm tra grain và chất lượng dữ liệu.
