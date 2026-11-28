# P2 — Sổ giả định và quyết định dữ liệu

Snapshot: `fmcg_initial` · Database: `fmcg` · Schema nguồn đã nạp: `raw`.

Sổ này tách **điều brief mô tả**, **điều đo được trong snapshot**, và **giả định phân tích**. Không xem SQL tham khảo trong brief là định nghĩa nghiệp vụ đã được xác nhận.

| Mã | Giả định / câu hỏi | Bằng chứng hiện có | Trạng thái và cách dùng trong P2 |
|---|---|---|---|
| A1 | `sales.total_price` có dùng được làm doanh thu không? | P1 profile trên `raw.sales`: 6,758,125/6,758,125 dòng bằng 0; truy vấn nằm trong `sql/profile/02_measures_dates.sql`. | **Đã kiểm chứng cho snapshot này: không dùng.** `staging` chỉ giữ `total_price_raw`; không tính KPI tiền từ cột này. |
| A2 | `products.price` là giá niêm yết một đơn vị? | Brief mô tả merchandising quyết định giá niêm yết; SQL tham khảo dùng `quantity × price`. `price` có 452 giá trị, không NULL/0/âm; min 0.0449, max 99.8755. | **Có căn cứ nhưng chưa phải xác nhận từ data owner.** Giữ `price_raw`; chưa dùng trong KPI P2. |
| A3 | `discount` là tỷ lệ 0–1? | P1 thấy các mức 0, 0.10, 0.20; không NULL và tất cả thuộc [0,1]. Brief/SQL tham khảo diễn giải bằng `(1-discount)`. | **Giả định có căn cứ, chưa xác nhận chính thức.** Tạo cờ phạm vi; không áp dụng vào số đo trong P2 v1. |
| A4 | `transaction_number` định danh hóa đơn có nhiều dòng? | 6,758,125 dòng có 6,758,125 `transaction_number` khác nhau; mỗi mã đúng một dòng. Vì các nhóm đều chỉ có một dòng nên có 0 mã lệch customer/date giữa các dòng. Brief gọi dữ liệu là line-item của hóa đơn, mâu thuẫn với quan sát này. | **Không dùng mã này làm basket trong snapshot hiện tại.** Basket proxy P2 là `(customer_id, sales_day)` và chỉ dùng cho KPI có nhãn “proxy”. Kết quả proxy: 5,203,059 customer-days; cả 98,759 khách (100%) có ít nhất 2 customer-days. Không diễn giải thành số hóa đơn đã xác minh. |
| A5 | `quantity <= 0` là trả hàng hay lỗi? | P1 thấy 0 dòng có quantity NULL hoặc <= 0; min 1, max 25. | **Chưa biết ngữ nghĩa nhưng không có dòng bị ảnh hưởng.** Cờ vẫn được tạo; nếu snapshot mới có giá trị này thì cần điều tra trước khi quyết định KPI. |
| A6 | Khoảng ngày và tháng dở? | P1: min `2018-01-01`, max `2018-05-09`; 67,526 ngày NULL; không có ngày ngoài 2018-01-01 đến hết 2018-05-09. | **Đã chốt:** dải hợp lệ `[2018-01-01, 2018-05-10)`. May chỉ có 9 ngày; tách riêng hoặc chuẩn hóa theo ngày khi so sánh. Q9 dùng ngày cuối dữ liệu thực tế. |
| A7 | Đơn vị tiền có phải USD? | Q1 trong brief yêu cầu USD; schema dữ liệu không có cột tiền tệ. Một tài liệu phân tích công khai thứ cấp về bộ Kaggle ghi giá sản phẩm bằng USD: [FreshMart Sales analysis PDF](https://assets.nextleap.app/submissions/NL_FreshMart-3daa77c1-4886-47fd-9496-0a498e57e4a1.pdf). | **Chưa xác nhận từ data card gốc.** KPI tiền không thuộc P2 v1. Nếu mở sau, ghi nhãn đơn vị theo bằng chứng và nêu đây là giả định nếu chưa xác minh được. |
| A8 | Nguồn dataset và giấy phép? | Cấu trúc 7 bảng, 41 cột, tên trường và 6,758,125 dòng khớp với [Grocery Sales Database trên Kaggle](https://www.kaggle.com/datasets/andrexibiza/grocery-sales-dataset); một reproduction công khai cũng ghi Kaggle là nguồn. | **Nguồn gốc nhiều khả năng đã nhận diện; giấy phép chưa xác minh.** Trang Kaggle không trả nội dung metadata license trong lần tra cứu này. Trước khi public repo/portfolio, mở data card Kaggle và ghi đúng license, attribution, điều kiện sử dụng. Không suy ra license chỉ vì dataset tải được. |

## Quyết định mô hình cho P2 v1

- Grain `staging.sales`: một dòng tương ứng một dòng `raw.sales`, giữ `sales_id`.
- Không dùng `transaction_number` làm khóa hóa đơn vì snapshot cho thấy mỗi mã chỉ xuất hiện một lần.
- KPI basket/khách quay lại tạm dùng proxy `(customer_id, sales_day)`, chỉ khi cả hai trường hợp lệ; luôn ghi nhãn proxy. Không đưa basket size, AOV hoặc product-pair vào dashboard v1.
- Tháng 5 được gắn theo ngày thực tế, không so tổng tháng 5 với tháng đủ.
- P2 v1 chỉ tạo KPI số lượng. `discount_raw`, `price_raw`, `total_price_raw` được giữ nguyên; không tính revenue, discount amount hay discount rate.
- Không xóa dòng staging. Dòng lỗi hoặc thiếu khóa được giữ với cờ; điều kiện đưa vào từng KPI được nêu riêng trong truy vấn KPI.

## Nguồn tham khảo và giới hạn A8

Kaggle source slug: `andrexibiza/grocery-sales-dataset`. Trang chính: https://www.kaggle.com/datasets/andrexibiza/grocery-sales-dataset. Dấu hiệu đối chiếu thêm về khoảng thời gian và số dòng: [Grocery Sales Analysis reproduction](https://github.com/harry1321/Grocery-Sales-Analysis). Đây là bằng chứng nhận diện nguồn, không thay thế data card/license của publisher.

Tại ngày lập sổ, giấy phép Kaggle chưa đọc/xác minh được bằng metadata công khai có thể truy cập. Trạng thái này phải được giữ là **pending** cho tới khi người dùng kiểm tra trang gốc; không công bố repo có dữ liệu hoặc tuyên bố license trước khi xác minh.

## Trạng thái thực thi P2

Người dùng đã chạy `02a`–`02d` trên `localhost`, database `fmcg`, và cung cấp output. `02c` kết thúc bằng **All staging checks passed**: cả 7 row count bằng raw, SUM(quantity) bằng 87,882,708, khóa staging duy nhất, cờ khớp raw, không có NULL mới do ép kiểu, MIN/MAX ngày bằng nhau và bridge inner join sản phẩm khớp.

Sau khi nhận output, bản script `02c` được chỉnh để lọc ngày NULL tường minh khi tính MIN/MAX (bỏ bốn cảnh báo aggregate không nghiêm trọng); bản `02d` được chỉnh nhãn PRINT sang ASCII để tránh mojibake trong sqlcmd. Các thay đổi này không đổi logic KPI. Output người dùng cung cấp là từ lần chạy trước chỉnh sửa; nên chạy lại chỉ `02c` và `02d` để xác nhận bản cuối và lấy output sạch.
