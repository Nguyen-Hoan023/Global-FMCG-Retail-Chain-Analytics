# Kế hoạch làm sạch và chuẩn hóa trước mart/dashboard

Phạm vi dựa trên snapshot `fmcg_initial` và kết quả profiling/P2 trong [data_quality.md](data_quality.md). `raw` là bản gốc bất biến; mọi xử lý nghiệp vụ ở staging/mart. Hiện P2 đã tạo staging, giữ nguyên số dòng và `02c` đã đối chiếu thành công.

## Phát hiện và cách xử lý

| Mã | Phát hiện đã đo | Xử lý trong staging/mart | Ảnh hưởng KPI | Trạng thái |
|---|---|---|---|---|
| DQ-SALES-001 | `sales_date` NULL: 67,526/6,758,125 dòng (1.00%); các dòng này có 879,161 units | Không xóa. Staging giữ NULL và gắn `is_date_in_range=0`. Trong mart gán Date key `Unknown` hoặc loại khỏi riêng KPI theo ngày/tháng, công bố số dòng và units không có ngày. | Không ảnh hưởng tổng units; ảnh hưởng xu hướng thời gian, customer-day basket và rolling windows. | Flag ở staging; Date `Unknown` còn thuộc thiết kế mart. |
| DQ-CUSTOMER-001 | `customers.middle_initial` NULL: 977/98,759 (0.99%) | Giữ NULL, không tự điền; không ảnh hưởng khóa hoặc tổng hợp. | Không ảnh hưởng số lượng bán, doanh thu hay customer count. | Đã giữ trong staging. |
| DQ-MEASURE-001 | `sales.total_price` bằng 0 ở 6,758,125/6,758,125 dòng | Giữ ở `total_price_raw`, không dùng làm doanh thu. | Mọi KPI revenue/AOV/spend dựa trên cột này đều sai. | Đã giữ raw value; revenue bị khóa. |
| DQ-MEASURE-002 | Discount chỉ có 0, 0.10, 0.20; NULL/ngoài [0,1] = 0 dòng. `products.price` NULL/0/âm = 0/452. | Giữ `discount_raw` và `price_raw`; staging chỉ gắn cờ phạm vi. Chưa áp dụng công thức tiền cho tới khi xác nhận discount là tỷ lệ, price là đơn giá và đơn vị tiền. | Quantity không bị ảnh hưởng; revenue/discount amount đang pending. | Cờ đã có; ngữ nghĩa nghiệp vụ chưa xác minh. |
| DQ-GRAIN-001 | `transaction_number` có 6,758,125 mã trên 6,758,125 dòng; mỗi mã đúng một dòng | Giữ grain Fact là một dòng `raw.sales`, khóa kỹ thuật `sales_id`. Không coi `transaction_number` là invoice/basket đã xác minh. Không deduplicate theo mã này. | AOV, số hóa đơn, basket size, repeat-invoice và co-purchase chưa đáng tin. | Đã ghi giả định A4; cần nguồn nghiệp vụ xác nhận. |
| DQ-DIM-001 | Top SKU cho thấy một số tên có vẻ lệch category: Chicken Wings → Snails, Mussels → Confections, Wine → Dairy, Yoghurt Tubes → Seafood, Cream Of Tartar → Meat. | Không tự sửa bằng suy luận từ tên. Đối chiếu catalog gốc hoặc data owner; nếu không xác minh được, giữ category nguồn và ghi giới hạn. | Có thể làm sai xếp hạng/category mix và khuyến nghị restock. | Cần xác minh taxonomy. |
| DQ-GEO-001 | Fact chỉ thuộc United States; chỉ 1/206 country members được tham chiếu. Country codes là mã nội bộ, không phải ISO. | Giữ đủ reference rows trong raw/staging. Không quy đổi sang ISO nếu chưa có mapping chính thức; nêu rõ coverage trong dashboard. | Không thể so sánh doanh thu giữa quốc gia. Q3 hiện đếm khách trong customer master theo thành phố, không đo doanh số thành phố. | Đã xác nhận giới hạn snapshot. |
| DQ-TIME-001 | Snapshot 2018-01-01 đến 2018-05-09; May chỉ có 9 ngày; không thiếu ngày lịch trong phần có ngày. | Giữ ngày thực tế. Tách May 1–9 hoặc so theo daily average; không so tổng May với tháng đầy đủ và không ngoại suy cả tháng. | Ảnh hưởng monthly trend/MoM. | Đã chốt phạm vi ngày. |

## Các kiểm tra không phát hiện lỗi cần sửa

- Không phát hiện NULL/≤0 ở `quantity`; toàn bộ 6,758,125 dòng có quantity hợp lệ, tổng **87,882,708 units**.
- Không có missing/orphan product, customer hoặc employee keys trong sales; không có orphan trong các quan hệ dimension đã kiểm tra.
- Không phát hiện duplicate descriptive profiles của product/customer theo tiêu chí P1. Các PK của cả 7 staging tables duy nhất.
- Không có NULL mới do `TRY_CONVERT`; row count từng bảng và `SUM(quantity)` staging khớp raw.
- Các trường phân loại được kiểm tra không có khoảng trắng đầu/cuối hay biến thể hoa/thường đáng kể. Trim và chuẩn hóa gender trong staging là chuẩn hóa phòng ngừa; không cần thêm mapping cho snapshot hiện tại.
- Giờ bán, số dòng theo nhân viên và quantity trung bình theo discount có phân phối gần đều. Đây là tín hiệu có thể là dữ liệu mô phỏng, chưa phải lỗi để cân bằng hoặc xóa.

## Thứ tự công việc trước dashboard

1. **Giữ P2 như hiện tại:** raw bất biến; staging giữ đủ dòng và cờ; không xóa dòng theo cờ.
2. **Chốt invoice semantics:** hỏi data card/nguồn sở hữu dữ liệu xem `transaction_number` có thực sự là invoice id không. Nếu chưa xác minh, chỉ trình bày customer-day như proxy và không đưa AOV/basket/co-purchase lên dashboard.
3. **Chốt money semantics:** xác nhận đơn vị/ý nghĩa `products.price`, thang `discount`, currency và lý do `total_price` toàn 0. Cho tới khi đó không hiển thị revenue, AOV, spend quartile hoặc margin.
4. **Xác minh product-category mapping:** kiểm tra các cặp bất thường với catalog gốc. Chỉ sửa ở mart bằng bảng mapping có nguồn và người duyệt; không update raw.
5. **Dựng mart v1 cho số lượng:** `dim_product`, `dim_category`, `dim_customer`, `dim_employee`, `dim_date` và `fact_sales` ở grain một dòng sales. Date NULL đi vào Unknown; KPI theo thời gian công bố mẫu số. Tạo KPI sales lines, units sold, category/SKU mix.
6. **Dùng tháng đúng phạm vi:** tách May 1–9 hoặc chuẩn hóa theo ngày; không so tổng tháng chưa đủ với Jan–Apr.
7. **Kiểm tra trước dashboard:** row counts/units khớp; các cờ có số liệu giải thích được; mọi KPI có grain, filter, xử lý NULL và giới hạn ghi trong tài liệu.
8. **Hoàn thiện A8 trước khi public:** xác minh data card và license Kaggle; ghi nguồn/attribution/điều kiện sử dụng trong README.

## Quy tắc quyết định loại dòng

Không loại dòng ở staging. Ở mart, chỉ lọc theo KPI cụ thể:

- Tổng units: giữ mọi dòng có `is_quantity_valid=1`, kể cả dòng thiếu ngày hoặc khách (snapshot hiện không có quantity invalid/thiếu key).
- KPI theo thời gian: dùng `is_date_in_range=1`; trình bày riêng 67,526 dòng và 879,161 units thiếu ngày.
- KPI khách hàng: yêu cầu `customer_key_status='ok'`; basket proxy còn yêu cầu `sales_day IS NOT NULL`.
- KPI theo sản phẩm: yêu cầu `product_key_status='ok'`.
- Không lọc theo `discount` hoặc `total_price_raw` trong KPI số lượng.
