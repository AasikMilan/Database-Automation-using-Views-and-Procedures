USE ecommerce_db;
SET SQL_SAFE_UPDATES = 0;

CREATE OR REPLACE VIEW vw_Customer_Order_Report AS
SELECT c.Customer_Name, o.Order_ID, o.Order_Date, o.Total_Amount, o.Order_Status
FROM customers c INNER JOIN orders o ON c.Customer_ID = o.Customer_ID;

CREATE OR REPLACE VIEW vw_Product_Sales_Report AS
SELECT p.Product_Name, COALESCE(SUM(od.Quantity), 0) AS Quantity_Sold,
       COALESCE(ROUND(SUM(od.Quantity * od.Price), 2), 0) AS Total_Revenue
FROM products p LEFT JOIN order_details od ON p.Product_ID = od.Product_ID
GROUP BY p.Product_ID, p.Product_Name;

CREATE OR REPLACE VIEW vw_Payment_Status AS
SELECT o.Order_ID, p.Payment_Mode, p.Payment_Status, p.Transaction_Amount
FROM orders o INNER JOIN payments p ON o.Order_ID = p.Order_ID;

CREATE OR REPLACE VIEW vw_Customer_Spending AS
SELECT c.Customer_ID, c.Customer_Name, COUNT(DISTINCT o.Order_ID) AS Total_Orders,
       ROUND(COALESCE(SUM(o.Total_Amount), 0), 2) AS Total_Spent
FROM customers c LEFT JOIN orders o ON c.Customer_ID = o.Customer_ID
GROUP BY c.Customer_ID, c.Customer_Name;

CREATE OR REPLACE VIEW vw_Inventory_Status AS
SELECT p.Product_Name, p.Stock_Quantity,
       CASE WHEN p.Stock_Quantity = 0 THEN 'Out of Stock'
            WHEN p.Stock_Quantity < 20 THEN 'Low Stock'
            ELSE 'Available' END AS Stock_Status
FROM products p;

DROP PROCEDURE IF EXISTS sp_PlaceOrder;
DELIMITER $$
CREATE PROCEDURE sp_PlaceOrder(
    IN p_Customer_ID INT, IN p_Product_ID INT,
    IN p_Quantity INT, IN p_Payment_Mode VARCHAR(20)
)
BEGIN
    DECLARE v_Price DECIMAL(10,2);
    DECLARE v_Order_ID INT;
    DECLARE v_Total DECIMAL(12,2);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN ROLLBACK; SELECT 'Order placement failed' AS Message; END;
    START TRANSACTION;
    SELECT Price INTO v_Price FROM products WHERE Product_ID = p_Product_ID;
    SET v_Total = v_Price * p_Quantity;
    INSERT INTO orders (Customer_ID, Order_Date, Total_Amount, Order_Status)
    VALUES (p_Customer_ID, CURDATE(), v_Total, 'Pending');
    SET v_Order_ID = LAST_INSERT_ID();
    INSERT INTO order_details (Order_ID, Product_ID, Quantity, Price)
    VALUES (v_Order_ID, p_Product_ID, p_Quantity, v_Price);
    UPDATE products SET Stock_Quantity = Stock_Quantity - p_Quantity WHERE Product_ID = p_Product_ID;
    INSERT INTO payments (Order_ID, Payment_Date, Payment_Mode, Payment_Status, Transaction_Amount)
    VALUES (v_Order_ID, CURDATE(), p_Payment_Mode, 'Pending', v_Total);
    COMMIT;
    SELECT v_Order_ID AS New_Order_ID, v_Total AS Order_Total, 'Order placed successfully' AS Message;
END$$
DELIMITER ;

DROP PROCEDURE IF EXISTS sp_UpdateOrderStatus;
DELIMITER $$
CREATE PROCEDURE sp_UpdateOrderStatus(IN p_Order_ID INT, IN p_New_Status VARCHAR(20))
BEGIN
    IF p_New_Status NOT IN ('Pending','Shipped','Delivered','Cancelled') THEN
        SELECT 'Invalid status' AS Message;
    ELSE
        UPDATE orders SET Order_Status = p_New_Status WHERE Order_ID = p_Order_ID;
        SELECT p_Order_ID AS Order_ID, p_New_Status AS New_Status, 'Status updated' AS Message;
    END IF;
END$$
DELIMITER ;

DROP PROCEDURE IF EXISTS sp_GetCustomerPurchaseHistory;
DELIMITER $$
CREATE PROCEDURE sp_GetCustomerPurchaseHistory(IN p_Customer_ID INT)
BEGIN
    SELECT o.Order_ID, o.Order_Date, p.Product_Name, od.Quantity, od.Price,
           (od.Quantity * od.Price) AS Line_Total, o.Order_Status
    FROM orders o
    INNER JOIN order_details od ON o.Order_ID = od.Order_ID
    INNER JOIN products p ON od.Product_ID = p.Product_ID
    WHERE o.Customer_ID = p_Customer_ID ORDER BY o.Order_Date DESC;
    SELECT COUNT(DISTINCT o.Order_ID) AS Total_Orders, ROUND(SUM(o.Total_Amount), 2) AS Total_Spent
    FROM orders o WHERE o.Customer_ID = p_Customer_ID;
END$$
DELIMITER ;

DROP PROCEDURE IF EXISTS sp_AutomateOrderProcessing;
DELIMITER $$
CREATE PROCEDURE sp_AutomateOrderProcessing(
    IN p_Customer_ID INT, IN p_Product_ID INT,
    IN p_Quantity INT, IN p_Payment_Mode VARCHAR(20)
)
BEGIN
    DECLARE v_Price DECIMAL(10,2);
    DECLARE v_Stock INT;
    DECLARE v_Order_ID INT;
    DECLARE v_Total DECIMAL(12,2);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN ROLLBACK; SELECT 'Automation failed' AS Message; END;
    START TRANSACTION;
    SELECT Price, Stock_Quantity INTO v_Price, v_Stock FROM products WHERE Product_ID = p_Product_ID;
    IF v_Stock < p_Quantity THEN
        ROLLBACK; SELECT 'Insufficient stock' AS Message;
    ELSE
        SET v_Total = v_Price * p_Quantity;
        INSERT INTO orders (Customer_ID, Order_Date, Total_Amount, Order_Status)
        VALUES (p_Customer_ID, CURDATE(), v_Total, 'Pending');
        SET v_Order_ID = LAST_INSERT_ID();
        INSERT INTO order_details (Order_ID, Product_ID, Quantity, Price)
        VALUES (v_Order_ID, p_Product_ID, p_Quantity, v_Price);
        UPDATE products SET Stock_Quantity = Stock_Quantity - p_Quantity WHERE Product_ID = p_Product_ID;
        INSERT INTO payments (Order_ID, Payment_Date, Payment_Mode, Payment_Status, Transaction_Amount)
        VALUES (v_Order_ID, CURDATE(), p_Payment_Mode, 'Pending', v_Total);
        UPDATE orders SET Order_Status = 'Pending' WHERE Order_ID = v_Order_ID;
        COMMIT;
        SELECT v_Order_ID AS Order_ID, v_Total AS Total, 'Automation completed' AS Message;
    END IF;
END$$
DELIMITER ;

DROP PROCEDURE IF EXISTS sp_UpdateInventory;
DELIMITER $$
CREATE PROCEDURE sp_UpdateInventory(IN p_Product_ID INT, IN p_Quantity_Change INT)
BEGIN
    UPDATE products SET Stock_Quantity = Stock_Quantity + p_Quantity_Change WHERE Product_ID = p_Product_ID;
    SELECT p.Product_ID, p.Product_Name, p.Stock_Quantity,
           CASE WHEN p.Stock_Quantity = 0 THEN 'Out of Stock'
                WHEN p.Stock_Quantity < 20 THEN 'Low Stock'
                ELSE 'Available' END AS Stock_Status
    FROM products p WHERE p.Product_ID = p_Product_ID;
END$$
DELIMITER ;

DROP PROCEDURE IF EXISTS sp_LowStockReport;
DELIMITER $$
CREATE PROCEDURE sp_LowStockReport()
BEGIN
    SELECT p.Product_ID, p.Product_Name, p.Stock_Quantity,
           CASE WHEN p.Stock_Quantity = 0 THEN 'Out of Stock'
                WHEN p.Stock_Quantity < 20 THEN 'Low Stock'
                ELSE 'Available' END AS Stock_Status
    FROM products p WHERE p.Stock_Quantity < 20 ORDER BY p.Stock_Quantity ASC;
END$$
DELIMITER ;

DROP PROCEDURE IF EXISTS sp_DailySalesReport;
DELIMITER $$
CREATE PROCEDURE sp_DailySalesReport(IN p_Date DATE)
BEGIN
    SELECT o.Order_Date, COUNT(DISTINCT o.Order_ID) AS Total_Orders,
           ROUND(SUM(o.Total_Amount), 2) AS Daily_Revenue,
           ROUND(AVG(o.Total_Amount), 2) AS Avg_Order_Value
    FROM orders o WHERE o.Order_Date = p_Date AND o.Order_Status != 'Cancelled'
    GROUP BY o.Order_Date;
END$$
DELIMITER ;

DROP PROCEDURE IF EXISTS sp_MonthlyRevenueReport;
DELIMITER $$
CREATE PROCEDURE sp_MonthlyRevenueReport(IN p_Year INT, IN p_Month INT)
BEGIN
    SELECT YEAR(Order_Date) AS Year, MONTH(Order_Date) AS Month,
           COUNT(*) AS Total_Orders, ROUND(SUM(Total_Amount), 2) AS Monthly_Revenue
    FROM orders WHERE YEAR(Order_Date) = p_Year AND MONTH(Order_Date) = p_Month
      AND Order_Status != 'Cancelled'
    GROUP BY YEAR(Order_Date), MONTH(Order_Date);
END$$
DELIMITER ;

DROP PROCEDURE IF EXISTS sp_CustomerPurchaseReport;
DELIMITER $$
CREATE PROCEDURE sp_CustomerPurchaseReport()
BEGIN
    SELECT c.Customer_Name, COUNT(DISTINCT o.Order_ID) AS Orders,
           ROUND(SUM(o.Total_Amount), 2) AS Amount
    FROM customers c INNER JOIN orders o ON c.Customer_ID = o.Customer_ID
    GROUP BY c.Customer_ID, c.Customer_Name ORDER BY Amount DESC;
END$$
DELIMITER ;

DROP FUNCTION IF EXISTS fn_CalculateTotalSales;
DELIMITER $$
CREATE FUNCTION fn_CalculateTotalSales(p_StartDate DATE, p_EndDate DATE)
RETURNS DECIMAL(12,2) DETERMINISTIC READS SQL DATA
BEGIN
    DECLARE v_Total DECIMAL(12,2);
    SELECT ROUND(COALESCE(SUM(Total_Amount), 0), 2) INTO v_Total
    FROM orders WHERE Order_Date BETWEEN p_StartDate AND p_EndDate AND Order_Status != 'Cancelled';
    RETURN v_Total;
END$$
DELIMITER ;

DROP FUNCTION IF EXISTS fn_CustomerTotalSpending;
DELIMITER $$
CREATE FUNCTION fn_CustomerTotalSpending(p_Customer_ID INT)
RETURNS DECIMAL(12,2) DETERMINISTIC READS SQL DATA
BEGIN
    DECLARE v_Spent DECIMAL(12,2);
    SELECT ROUND(COALESCE(SUM(Total_Amount), 0), 2) INTO v_Spent
    FROM orders WHERE Customer_ID = p_Customer_ID AND Order_Status != 'Cancelled';
    RETURN v_Spent;
END$$
DELIMITER ;

DROP FUNCTION IF EXISTS fn_ProductRevenue;
DELIMITER $$
CREATE FUNCTION fn_ProductRevenue(p_Product_ID INT)
RETURNS DECIMAL(12,2) DETERMINISTIC READS SQL DATA
BEGIN
    DECLARE v_Revenue DECIMAL(12,2);
    SELECT ROUND(COALESCE(SUM(Quantity * Price), 0), 2) INTO v_Revenue
    FROM order_details WHERE Product_ID = p_Product_ID;
    RETURN v_Revenue;
END$$
DELIMITER ;

SELECT * FROM vw_Customer_Order_Report ORDER BY Order_Date DESC;
SELECT * FROM vw_Product_Sales_Report ORDER BY Total_Revenue DESC;
SELECT * FROM vw_Payment_Status ORDER BY Order_ID;
SELECT * FROM vw_Customer_Spending ORDER BY Total_Spent DESC;
SELECT * FROM vw_Inventory_Status ORDER BY Stock_Status;
CALL sp_LowStockReport();
CALL sp_CustomerPurchaseReport();
CALL sp_DailySalesReport('2024-03-01');
CALL sp_MonthlyRevenueReport(2024, 3);
CALL sp_GetCustomerPurchaseHistory(1);
SELECT fn_CalculateTotalSales('2024-03-01', '2024-03-10') AS Total_Sales;
SELECT fn_CustomerTotalSpending(1) AS Ajay_Spending;
SELECT fn_ProductRevenue(1) AS Laptop_Revenue;
CALL sp_PlaceOrder(1, 3, 2, 'UPI');
CALL sp_UpdateOrderStatus(12, 'Shipped');
CALL sp_AutomateOrderProcessing(2, 2, 1, 'Credit Card');
CALL sp_UpdateInventory(1, 50);
SELECT * FROM vw_Product_Sales_Report WHERE Quantity_Sold > 0 ORDER BY Total_Revenue DESC;
