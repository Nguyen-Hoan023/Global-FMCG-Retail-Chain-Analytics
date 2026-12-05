# Power BI · Tổng quan bán hàng Xóm Mart

Trang này trả lời ba câu hỏi: toàn snapshot bán được bao nhiêu, tháng nào nổi bật, và cơ cấu ngành hàng thay đổi ra sao. Phạm vi ngày đã biết là **01/01–09/05/2018**.

## 1. Bố cục và hành vi khi chọn kỳ

| Vị trí | Visual | Hành vi |
|---|---|---|
| Đầu trang | Tiêu đề, nút điều hướng trang, hai slicer **Kỳ xem** và **Chỉ số xu hướng** | Mặc định **Toàn snapshot** và **Doanh thu thuần**. |
| Hàng KPI | 4 Card: doanh thu thuần, số lượng bán, giá trị chiết khấu, số dòng bán | Đổi theo kỳ xem. Toàn snapshot giữ cả dòng chưa biết ngày. |
| Giữa trái | Clustered column chart theo tháng | Luôn hiện T1–T5. Nút chỉ số đổi doanh thu ↔ số lượng. Kỳ xem chỉ đổi màu cột được chọn. |
| Giữa phải | Kỳ này, kỳ trước, Δ% | Dùng cùng chỉ số với biểu đồ. Mặc định so kỳ mới nhất. Tháng 5 so **01–09/05 với 01–09/04**. |
| Hàng dưới | Matrix ngành × tháng | Luôn hiện T1–T5. Mỗi ô là tỷ trọng **số lượng** của ngành trong tháng đó. |
| Chân trang | Ghi chú nguồn và ngày thiếu | Giải thích khoảng thời gian, phần chưa biết ngày và ý nghĩa doanh thu. |

Canh canvas 16:9. Đặt cả bốn KPI trên một hàng, dành khoảng hai phần ba chiều rộng hàng giữa cho biểu đồ và một phần ba cho khối so sánh. Ở cuối trang, dùng ma trận với 11 dòng ngành hàng và 5 cột tháng. Dùng một màu nhấn cho tháng được chọn. Cho tháng 5 một nhãn riêng để người xem nhận ra đây là kỳ dở.

## 2. Chuẩn bị model và hai bộ chọn

1. Trong **Model view**, giữ bốn quan hệ active `1:*`, chiều lọc `Single` từ dim sang fact, nối lần lượt theo `date_key`, `product_key`, `customer_key`, `employee_key`. Kiểm tra `full_date` là kiểu **Date**, `year_month` là **Text**. Dòng `date_key = -1` có `full_date` rỗng. DAX bên dưới dùng khoảng ngày tường minh trên bảng ngày hiện tại.
2. Nếu đang dùng slicer lấy từ `mart dim_date[year_month]` ở bản thử, thay bằng bảng `OV Kỳ xem` dưới đây. Hai bảng mới đều **độc lập**, giữ nguyên trạng thái không có quan hệ trong Model view. Measure chuyển lựa chọn kỳ thành bộ lọc ngày ở nơi cần, nên biểu đồ và ma trận giữ nguyên năm tháng. [Quan hệ và bảng độc lập trong Power BI](https://learn.microsoft.com/power-bi/transform-model/desktop-relationships-understand)
3. Trong **Modeling → New table**, dán lần lượt hai đoạn dưới đây. Danh sách kỳ được khai báo theo snapshot 2018 của project. Nếu thay snapshot, cập nhật danh sách này và nhãn trục tháng 5.

```dax
OV Kỳ xem =
DATATABLE (
    "Mã kỳ", STRING,
    "Nhãn kỳ", STRING,
    "Thứ tự", INTEGER,
    {
        { "ALL",     "Toàn snapshot", 0 },
        { "2018-01", "Tháng 1", 1 },
        { "2018-02", "Tháng 2", 2 },
        { "2018-03", "Tháng 3", 3 },
        { "2018-04", "Tháng 4", 4 },
        { "2018-05", "Tháng 5 · 01–09/05", 5 }
    }
)
```

```dax
OV Chỉ số xu hướng =
DATATABLE (
    "Mã chỉ số", INTEGER,
    "Nhãn chỉ số", STRING,
    {
        { 1, "Doanh thu thuần" },
        { 2, "Số lượng bán" }
    }
)
```

4. Chọn `OV Kỳ xem[Nhãn kỳ]` → **Column tools → Sort by column** → `Thứ tự`. Với `Nhãn chỉ số`, sắp theo `Mã chỉ số`. Tạo hai slicer bằng hai cột nhãn, bật **Single select**, tắt **Select all** nếu có và lưu mặc định với **Toàn snapshot** cùng **Doanh thu thuần**. [Slicer trong Power BI](https://learn.microsoft.com/power-bi/visuals/power-bi-visualization-slicers)
5. Tại `mart dim_date`, tạo **New column** sau rồi sắp xếp cột nhãn theo `year_month`. Dùng cột này trên trục biểu đồ và cột ma trận.

```dax
OV Nhãn tháng =
IF (
    'mart dim_date'[year_month] = "2018-05",
    "2018-05 · 01–09/05",
    'mart dim_date'[year_month]
)
```

## 3. Tạo measure nền và bốn thẻ KPI

Trong `mart fact_sales` chọn **New measure**. Tạo **mỗi dòng định nghĩa thành một measure riêng**. Nếu đã tạo bốn measure từ bản thử, dùng lại theo đúng tên. Trong tài liệu, các measure có tiền tố `OV` dành cho trang Tổng quan. Nếu Power BI đặt dấu `;` theo vùng, đổi dấu phân cách tham số `,` thành `;`.

```dax
Doanh thu thuần = SUM ( 'mart fact_sales'[net_revenue] )

Số lượng bán = SUM ( 'mart fact_sales'[quantity] )

Giá trị chiết khấu = SUM ( 'mart fact_sales'[discount_amount] )

Số dòng bán = COUNTROWS ( 'mart fact_sales' )

Giá trị trước chiết khấu = SUM ( 'mart fact_sales'[gross_amount] )

OV Mã kỳ = SELECTEDVALUE ( 'OV Kỳ xem'[Mã kỳ], "ALL" )

OV Nhãn kỳ xem = SELECTEDVALUE ( 'OV Kỳ xem'[Nhãn kỳ], "Toàn snapshot" )

OV Mã chỉ số = SELECTEDVALUE ( 'OV Chỉ số xu hướng'[Mã chỉ số], 1 )

OV Tên chỉ số = SELECTEDVALUE ( 'OV Chỉ số xu hướng'[Nhãn chỉ số], "Doanh thu thuần" )
```

`COUNTROWS` đếm số dòng bán ở grain `sales_id`. Các giá trị tiền lấy trực tiếp từ fact. Trong snapshot, `net_revenue` được tính theo `quantity × unit_price_used × (1 − discount_raw)` với giá danh mục. Dùng chú thích **“Doanh thu theo công thức tham khảo của nguồn, đơn vị theo đề bài”**. Nếu báo cáo ghi USD, nói rõ đó là đơn vị theo brief.

Tạo các measure dùng trên thẻ. Khi kỳ là `ALL`, measure giữ phạm vi lọc hiện hữu của trang. Khi chọn tháng, `TREATAS` áp mã kỳ lên `dim_date[year_month]`, rồi quan hệ ngày lọc xuống fact. [TREATAS trong DAX](https://learn.microsoft.com/dax/treatas-function-dax)

```dax
OV Doanh thu kỳ xem =
VAR Ky = [OV Mã kỳ]
RETURN
    IF ( Ky = "ALL", [Doanh thu thuần],
        CALCULATE ( [Doanh thu thuần], KEEPFILTERS ( TREATAS ( { Ky }, 'mart dim_date'[year_month] ) ) )
    )

OV Số lượng kỳ xem =
VAR Ky = [OV Mã kỳ]
RETURN
    IF ( Ky = "ALL", [Số lượng bán],
        CALCULATE ( [Số lượng bán], KEEPFILTERS ( TREATAS ( { Ky }, 'mart dim_date'[year_month] ) ) )
    )

OV Chiết khấu kỳ xem =
VAR Ky = [OV Mã kỳ]
RETURN
    IF ( Ky = "ALL", [Giá trị chiết khấu],
        CALCULATE ( [Giá trị chiết khấu], KEEPFILTERS ( TREATAS ( { Ky }, 'mart dim_date'[year_month] ) ) )
    )

OV Số dòng kỳ xem =
VAR Ky = [OV Mã kỳ]
RETURN
    IF ( Ky = "ALL", [Số dòng bán],
        CALCULATE ( [Số dòng bán], KEEPFILTERS ( TREATAS ( { Ky }, 'mart dim_date'[year_month] ) ) )
    )

OV Giá trị trước chiết khấu kỳ xem =
VAR Ky = [OV Mã kỳ]
RETURN
    IF ( Ky = "ALL", [Giá trị trước chiết khấu],
        CALCULATE ( [Giá trị trước chiết khấu], KEEPFILTERS ( TREATAS ( { Ky }, 'mart dim_date'[year_month] ) ) )
    )
```

Đặt bốn thẻ KPI theo thứ tự **Doanh thu thuần → Số lượng bán → Giá trị chiết khấu → Số dòng bán**. Gắn measure `OV Nhãn kỳ xem` vào một Card nhỏ cạnh tiêu đề hoặc tiêu đề động của khối KPI. Có thể đưa `OV Giá trị trước chiết khấu kỳ xem` vào tooltip của thẻ doanh thu. Tắt viết tắt số bằng **Display units → None** khi đối chiếu. Đặt hai thẻ tiền 2 chữ số thập phân và hai thẻ đếm ở dạng số nguyên.

## 4. Dựng biểu đồ xu hướng

```dax
OV Giá trị chỉ số =
SWITCH ( [OV Mã chỉ số], 2, [Số lượng bán], [Doanh thu thuần] )

OV Tiêu đề xu hướng = [OV Tên chỉ số] & " theo tháng · 2018"

OV Màu cột tháng =
VAR Ky = [OV Mã kỳ]
VAR ThangTrenTruc = SELECTEDVALUE ( 'mart dim_date'[year_month] )
RETURN
    SWITCH (
        TRUE (),
        Ky = "ALL", "#278577",
        Ky = ThangTrenTruc, "#278577",
        "#9BAEAB"
    )

OV Số ngày trong phạm vi tháng =
COUNTROWS ( FILTER ( 'mart dim_date', 'mart dim_date'[date_key] <> -1 ) )

OV Số lượng mỗi ngày =
DIVIDE ( [Số lượng bán], [OV Số ngày trong phạm vi tháng] )

OV Số lượng lũy kế theo ngày =
VAR DenNgay = MAX ( 'mart dim_date'[full_date] )
RETURN
    IF ( NOT ISBLANK ( DenNgay ),
        CALCULATE (
            [Số lượng bán],
            FILTER ( ALL ( 'mart dim_date' ),
                'mart dim_date'[date_key] <> -1 && 'mart dim_date'[full_date] <= DenNgay
            )
        )
    )
```

- **X-axis:** `mart dim_date[OV Nhãn tháng]`. Sort theo trục tháng, tăng dần. **Y-axis:** `[OV Giá trị chỉ số]`. Giữ Legend trống.
- **Filters on this visual:** `mart dim_date[date_key]` khác `-1`. Áp riêng cho visual. Chọn **Format visual → Columns → Color → fx → Field value** và chọn `[OV Màu cột tháng]`. Dùng `[OV Tiêu đề xu hướng]` ở **Title → fx**. [Biểu đồ cột và màu theo measure](https://learn.microsoft.com/power-bi/visuals/power-bi-visualization-column-charts)
- **Tooltips:** thêm `[OV Số ngày trong phạm vi tháng]`, `[OV Số lượng mỗi ngày]`, `[OV Số lượng lũy kế theo ngày]`. Số ngày ở đây đếm ngày lịch trong phạm vi snapshot. Tháng 5 có **9 ngày**. Lũy kế tháng cuối bỏ dòng thiếu ngày và phải bằng **87.003.547**.

## 5. Dựng khối so sánh kỳ

Quy tắc của snapshot này: T1–T4 là các tháng đủ ngày. T5 chỉ tới 09/05, nên so với cùng 9 ngày đầu của T4. Toàn snapshot mặc định mở kỳ T5 ở khối so sánh. T1 có giá trị kỳ này và hiện **Chưa có kỳ trước**.

Tạo các measure xác định cửa sổ ngày. Các measure bắt đầu và kết thúc kỳ dùng cho cả doanh thu và số lượng.

```dax
OV Ngày đầu snapshot =
CALCULATE ( MIN ( 'mart dim_date'[full_date] ), REMOVEFILTERS ( 'mart dim_date' ) )

OV Ngày cuối snapshot =
CALCULATE ( MAX ( 'mart dim_date'[full_date] ), REMOVEFILTERS ( 'mart dim_date' ) )

OV Bắt đầu kỳ này =
VAR Ky = [OV Mã kỳ]
VAR NgayCuoi = [OV Ngày cuối snapshot]
RETURN
    IF ( Ky = "ALL",
        DATE ( YEAR ( NgayCuoi ), MONTH ( NgayCuoi ), 1 ),
        DATE ( VALUE ( LEFT ( Ky, 4 ) ), VALUE ( RIGHT ( Ky, 2 ) ), 1 )
    )

OV Kết thúc kỳ này =
MIN ( EOMONTH ( [OV Bắt đầu kỳ này], 0 ), [OV Ngày cuối snapshot] )

OV Bắt đầu kỳ trước =
VAR BatDau = EDATE ( [OV Bắt đầu kỳ này], -1 )
RETURN IF ( BatDau >= [OV Ngày đầu snapshot], BatDau )

OV Kết thúc kỳ trước =
VAR BatDauTruoc = [OV Bắt đầu kỳ trước]
VAR KetThucNay = [OV Kết thúc kỳ này]
RETURN
    IF ( NOT ISBLANK ( BatDauTruoc ),
        VAR CuoiThangTruoc = EOMONTH ( BatDauTruoc, 0 )
        RETURN
            IF ( KetThucNay < EOMONTH ( KetThucNay, 0 ),
                MIN ( CuoiThangTruoc, BatDauTruoc + DAY ( KetThucNay ) - 1 ),
                CuoiThangTruoc
            )
    )
```

```dax
OV Giá trị kỳ này =
VAR BatDau = [OV Bắt đầu kỳ này]
VAR KetThuc = [OV Kết thúc kỳ này]
RETURN
    CALCULATE (
        [OV Giá trị chỉ số],
        FILTER ( ALL ( 'mart dim_date' ),
            'mart dim_date'[date_key] <> -1
                && 'mart dim_date'[full_date] >= BatDau
                && 'mart dim_date'[full_date] <= KetThuc
        )
    )

OV Giá trị kỳ trước =
VAR BatDau = [OV Bắt đầu kỳ trước]
VAR KetThuc = [OV Kết thúc kỳ trước]
RETURN
    IF ( NOT ISBLANK ( BatDau ),
        CALCULATE (
            [OV Giá trị chỉ số],
            FILTER ( ALL ( 'mart dim_date' ),
                'mart dim_date'[date_key] <> -1
                    && 'mart dim_date'[full_date] >= BatDau
                    && 'mart dim_date'[full_date] <= KetThuc
            )
        )
    )

OV Thay đổi so với kỳ trước =
VAR KyTruoc = [OV Giá trị kỳ trước]
RETURN
    IF ( NOT ISBLANK ( KyTruoc ), DIVIDE ( [OV Giá trị kỳ này] - KyTruoc, KyTruoc ) )

OV Tiêu đề so sánh =
IF ( [OV Mã kỳ] = "ALL", "Kỳ mới nhất · ", "So sánh kỳ · " ) & [OV Tên chỉ số]

OV Nhãn so sánh =
VAR HienTai = FORMAT ( [OV Bắt đầu kỳ này], "dd/MM" ) & "–" & FORMAT ( [OV Kết thúc kỳ này], "dd/MM" )
VAR BatDauTruoc = [OV Bắt đầu kỳ trước]
RETURN
    IF ( ISBLANK ( BatDauTruoc ), HienTai & " · Chưa có kỳ trước",
        HienTai & " so với " & FORMAT ( BatDauTruoc, "dd/MM" ) & "–" & FORMAT ( [OV Kết thúc kỳ trước], "dd/MM" )
    )
```

Đặt ba thẻ cho `[OV Giá trị kỳ này]`, `[OV Giá trị kỳ trước]`, `[OV Thay đổi so với kỳ trước]`. Định dạng thẻ Δ là **Percentage, 2 decimals**. Hiển thị `[OV Nhãn so sánh]` cạnh ba thẻ. Có thể dùng tiêu đề động `[OV Tiêu đề so sánh]` để luôn thấy tên chỉ số đang xem.

Để ba measure số động (`OV Giá trị chỉ số`, `OV Giá trị kỳ này`, `OV Giá trị kỳ trước`) giữ kiểu số và đổi số lẻ theo lựa chọn, đặt **Measure tools → Format → Dynamic** và dán cùng biểu thức sau vào chế độ **Format**. [Dynamic format strings](https://learn.microsoft.com/power-bi/create-reports/desktop-dynamic-format-strings)

```dax
IF ( [OV Mã chỉ số] = 2, "#,0", "#,0.00" )
```

## 6. Dựng ma trận cơ cấu ngành hàng

Tử số là số lượng của ngành ở ô hiện tại. Mẫu số bỏ bộ lọc ngành của ô, giữ nguyên tháng. Ví dụ một ngành bán 20 đơn vị trên tổng 100 của tháng thì tỷ trọng là 20%.

```dax
OV Tỷ trọng số lượng ngành =
DIVIDE (
    [Số lượng bán],
    CALCULATE ( [Số lượng bán], REMOVEFILTERS ( 'mart dim_product'[category_name] ) )
)

OV Thay đổi tỷ trọng ngành theo điểm phần trăm =
VAR NgayCuoiThangNay = MAX ( 'mart dim_date'[full_date] )
VAR DauThangTruoc = EOMONTH ( NgayCuoiThangNay, -2 ) + 1
VAR CuoiThangTruoc = EOMONTH ( NgayCuoiThangNay, -1 )
VAR DenNgay =
    IF ( NgayCuoiThangNay < EOMONTH ( NgayCuoiThangNay, 0 ),
        MIN ( CuoiThangTruoc, DauThangTruoc + DAY ( NgayCuoiThangNay ) - 1 ),
        CuoiThangTruoc
    )
VAR TyTrongTruoc =
    CALCULATE (
        [OV Tỷ trọng số lượng ngành],
        FILTER ( ALL ( 'mart dim_date' ),
            'mart dim_date'[date_key] <> -1
                && 'mart dim_date'[full_date] >= DauThangTruoc
                && 'mart dim_date'[full_date] <= DenNgay
        )
    )
RETURN
    IF ( HASONEVALUE ( 'mart dim_date'[year_month] ) && NOT ISBLANK ( TyTrongTruoc ),
        100 * ( [OV Tỷ trọng số lượng ngành] - TyTrongTruoc )
    )
```

- **Rows:** `mart dim_product[category_name]`. **Columns:** `mart dim_date[OV Nhãn tháng]`. **Values:** `[OV Tỷ trọng số lượng ngành]` ở dạng %. Lọc `date_key <> -1` ở cấp ma trận và tắt cột tổng qua các tháng nếu không cần. Có thể giữ hàng tổng cuối để đối chiếu 100% mỗi tháng.
- Thêm màu nền nhẹ theo tỷ trọng nếu cần. Khi thêm tooltip trang, cho hiện ngành, tháng, `[Số lượng bán]` và measure thay đổi tỷ trọng. Hiển thị measure thay đổi dạng **số thập phân** với nhãn **điểm %**. Chênh từ 12% lên 14% hiển thị **2 điểm %**. Cột T5 so tỷ trọng 01–09/05 với 01–09/04. Nếu chưa dựng tooltip, xem tạm hai measure trong một ma trận đối chiếu. [Tooltip trang báo cáo](https://learn.microsoft.com/power-bi/create-reports/desktop-tooltips)

## 7. Chốt tương tác và ghi chú cuối trang

- Giữ tương tác của slicer **Kỳ xem** với KPI, biểu đồ và khối so sánh. Biểu đồ đọc lựa chọn để đổi màu. Bảng độc lập giúp lựa chọn này không thu hẹp các tháng trên trục. Giữ tương tác của **Chỉ số xu hướng** với biểu đồ và khối so sánh.
- Nếu muốn người xem chỉ đổi phạm vi bằng slicer, chọn biểu đồ cột và ma trận lần lượt, rồi vào **Edit interactions** và đặt **None** cho tương tác đi tới các KPI và khối so sánh. [Điều chỉnh tương tác giữa visual](https://learn.microsoft.com/power-bi/create-reports/service-reports-visual-interactions)
- Ghi ở chân trang: **“Toàn snapshot gồm 67.526 dòng chưa biết ngày, tương ứng 879.161 đơn vị. Xu hướng, lũy kế và cơ cấu theo tháng chỉ dùng các dòng có ngày. T5 ghi nhận đến 09/05/2018.”**

## 8. Số chuẩn từ SQL Server local

| Kỳ | Dòng bán | Số lượng | Doanh thu thuần | Giá trị chiết khấu | Số ngày |
|---|---:|---:|---:|---:|---:|
| T1 | 1.607.050 | 20.900.454 | 1.030.735.897,00 | 31.741.946,57 | 31 |
| T2 | 1.451.366 | 18.862.843 | 929.204.217,48 | 28.675.309,01 | 28 |
| T3 | 1.609.190 | 20.930.945 | 1.032.200.775,73 | 31.893.546,50 | 31 |
| T4 | 1.556.091 | 20.229.466 | 997.268.501,06 | 30.882.424,36 | 30 |
| T5 · 01–09/05 | 466.902 | 6.079.839 | 299.832.435,92 | 9.274.846,38 | 9 |
| Chưa biết ngày | 67.526 | 879.161 | 43.203.818,87 | 1.345.446,63 | 0 |
| **Toàn snapshot** | **6.758.125** | **87.882.708** | **4.332.445.646,06** | **133.813.519,46** | **129** |

Doanh thu và chiết khấu được cộng từ giá trị đầy đủ rồi mới làm tròn khi hiển thị. Khi cộng thủ công các ô đã hiển thị 2 chữ số thập phân, có thể xuất hiện chênh 0,01.

| Thao tác | Kết quả cần thấy |
|---|---|
| Chọn **Toàn snapshot** | Bốn KPI khớp hàng tổng. Biểu đồ và ma trận có 5 tháng. Khối so sánh hiện kỳ mới nhất. |
| Chọn **T4** | KPI khớp hàng T4. Khối so sánh T4 với T3. Biểu đồ vẫn giữ 5 cột, T4 có màu nhấn. |
| Chọn **T5**, chỉ số **Doanh thu thuần** | 299.832.435,92 so với 298.740.290,13, khoảng **+0,37%**. |
| Chọn **T5**, chỉ số **Số lượng bán** | 6.079.839 so với 6.068.566, khoảng **+0,19%**. Bốn KPI vẫn theo T5, ma trận vẫn dùng số lượng. |
| Chọn **T1** | So sánh hiện “Chưa có kỳ trước” và Δ trống. |
| Xem tooltip cột T5 | 9 ngày trong phạm vi, khoảng 675.537 đơn vị/ngày nếu hiển thị số nguyên, lũy kế 87.003.547. |
| Xem ma trận | 11 ngành. Từng cột tháng cộng về 100% trước khi làm tròn. |

Câu diễn giải có thể đặt dưới tiêu đề sau khi đối chiếu: **“Tháng 3 dẫn đầu về doanh thu thuần và số lượng. Trong 9 ngày đầu tháng 5, doanh thu thuần tăng 0,37% so với cùng 9 ngày đầu tháng 4.”** Nếu muốn dùng câu này như kết luận toàn báo cáo, đặt nhãn **“Toàn snapshot”** bên cạnh vì câu không đổi theo slicer.

**Thứ tự thực hiện:** tạo measure nền và kiểm tra bốn tổng → thay slicer và hoàn thiện hành vi thẻ → dựng biểu đồ và tô tháng chọn → dựng so sánh kỳ → dựng ma trận, tooltip và ghi chú → đối chiếu các thao tác ở mục 8. Các số SQL đã được đọc từ mart. Các công thức và tương tác cần được đối chiếu trong Power BI sau khi dán vào file báo cáo.
