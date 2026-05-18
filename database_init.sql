-- 图书管理系统数据库初始化脚本

-- 创建数据库
CREATE DATABASE IF NOT EXISTS library_system CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE library_system;

-- 创建图书分类表
CREATE TABLE IF NOT EXISTS categories (
    id INT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE,
    description TEXT,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- 创建图书表
CREATE TABLE IF NOT EXISTS books (
    id INT AUTO_INCREMENT PRIMARY KEY,
    title VARCHAR(200) NOT NULL,
    author VARCHAR(100) NOT NULL,
    isbn VARCHAR(20) UNIQUE,
    category_id INT,
    price DECIMAL(10,2),
    stock_quantity INT DEFAULT 0,
    total_quantity INT DEFAULT 0,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL
);

-- 创建借阅记录表
CREATE TABLE IF NOT EXISTS borrow_records (
    id INT AUTO_INCREMENT PRIMARY KEY,
    book_id INT NOT NULL,
    borrower_name VARCHAR(100) NOT NULL,
    borrower_phone VARCHAR(20),
    borrow_date DATE NOT NULL,
    return_date DATE,
    expected_return_date DATE NOT NULL,
    status ENUM('borrowed', 'returned', 'overdue') DEFAULT 'borrowed',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (book_id) REFERENCES books(id) ON DELETE CASCADE
);

-- 创建库存日志表
CREATE TABLE IF NOT EXISTS stock_logs (
    id INT AUTO_INCREMENT PRIMARY KEY,
    book_id INT NOT NULL,
    operation_type ENUM('add', 'borrow', 'return') NOT NULL,
    quantity_change INT NOT NULL,
    before_quantity INT NOT NULL,
    after_quantity INT NOT NULL,
    operation_time TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    remark TEXT,
    FOREIGN KEY (book_id) REFERENCES books(id) ON DELETE CASCADE
);

-- 创建触发器：添加图书时自动记录库存日志
DELIMITER //
CREATE TRIGGER after_book_insert 
AFTER INSERT ON books
FOR EACH ROW
BEGIN
    IF NEW.stock_quantity > 0 THEN
        INSERT INTO stock_logs (book_id, operation_type, quantity_change, before_quantity, after_quantity, remark)
        VALUES (NEW.id, 'add', NEW.stock_quantity, 0, NEW.stock_quantity, '新增图书入库');
    END IF;
END//
DELIMITER ;

-- 创建触发器：更新图书库存时记录日志
DELIMITER //
CREATE TRIGGER after_book_update 
AFTER UPDATE ON books
FOR EACH ROW
BEGIN
    IF OLD.stock_quantity != NEW.stock_quantity THEN
        INSERT INTO stock_logs (book_id, operation_type, quantity_change, before_quantity, after_quantity, remark)
        VALUES (NEW.id, 'add', NEW.stock_quantity - OLD.stock_quantity, OLD.stock_quantity, NEW.stock_quantity, '库存更新');
    END IF;
END//
DELIMITER ;

-- 创建存储过程：更新图书信息
DELIMITER //
CREATE PROCEDURE UpdateBookInfo(
    IN p_book_id INT,
    IN p_title VARCHAR(200),
    IN p_author VARCHAR(100),
    IN p_price DECIMAL(10,2),
    IN p_category_id INT
)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;
    
    START TRANSACTION;
    
    UPDATE books 
    SET title = p_title,
        author = p_author,
        price = p_price,
        category_id = p_category_id,
        updated_at = CURRENT_TIMESTAMP
    WHERE id = p_book_id;
    
    COMMIT;
END//
DELIMITER ;

-- 创建存储过程：借阅图书
DELIMITER //
CREATE PROCEDURE BorrowBook(
    IN p_book_id INT,
    IN p_borrower_name VARCHAR(100),
    IN p_borrower_phone VARCHAR(20),
    IN p_expected_days INT
)
BEGIN
    DECLARE v_stock INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;
    
    START TRANSACTION;
    
    -- 检查库存
    SELECT stock_quantity INTO v_stock FROM books WHERE id = p_book_id;
    
    IF v_stock <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '图书库存不足';
    END IF;
    
    -- 更新库存
    UPDATE books SET stock_quantity = stock_quantity - 1 WHERE id = p_book_id;
    
    -- 添加借阅记录
    INSERT INTO borrow_records (book_id, borrower_name, borrower_phone, borrow_date, expected_return_date)
    VALUES (p_book_id, p_borrower_name, p_borrower_phone, CURDATE(), DATE_ADD(CURDATE(), INTERVAL p_expected_days DAY));
    
    -- 记录库存日志
    INSERT INTO stock_logs (book_id, operation_type, quantity_change, before_quantity, after_quantity, remark)
    VALUES (p_book_id, 'borrow', -1, v_stock, v_stock - 1, CONCAT('借阅者：', p_borrower_name));
    
    COMMIT;
END//
DELIMITER ;

-- 创建存储过程：归还图书
DELIMITER //
CREATE PROCEDURE ReturnBook(
    IN p_record_id INT
)
BEGIN
    DECLARE v_book_id INT;
    DECLARE v_borrower_name VARCHAR(100);
    DECLARE v_stock INT;
    DECLARE v_status VARCHAR(20);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;
    
    START TRANSACTION;
    
    -- 检查借阅记录是否存在且未归还
    SELECT book_id, borrower_name, status INTO v_book_id, v_borrower_name, v_status
    FROM borrow_records 
    WHERE id = p_record_id;
    
    IF v_book_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '借阅记录不存在';
    END IF;
    
    IF v_status = 'returned' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '图书已经归还';
    END IF;
    
    -- 获取当前库存
    SELECT stock_quantity INTO v_stock FROM books WHERE id = v_book_id;
    
    -- 更新借阅记录
    UPDATE borrow_records 
    SET status = 'returned', return_date = CURDATE()
    WHERE id = p_record_id;
    
    -- 更新图书库存
    UPDATE books SET stock_quantity = stock_quantity + 1 WHERE id = v_book_id;
    
    -- 记录库存日志
    INSERT INTO stock_logs (book_id, operation_type, quantity_change, before_quantity, after_quantity, remark)
    VALUES (v_book_id, 'return', 1, v_stock, v_stock + 1, CONCAT('归还者：', v_borrower_name));
    
    COMMIT;
END//
DELIMITER ;

-- 创建视图：图书详细信息视图
CREATE VIEW book_details AS
SELECT 
    b.id,
    b.title,
    b.author,
    b.isbn,
    c.name AS category_name,
    b.price,
    b.stock_quantity,
    b.total_quantity,
    (b.total_quantity - b.stock_quantity) AS borrowed_quantity,
    b.created_at,
    b.updated_at
FROM books b
LEFT JOIN categories c ON b.category_id = c.id;

-- 创建视图：借阅统计视图
CREATE VIEW borrow_statistics AS
SELECT 
    b.id AS book_id,
    b.title,
    b.author,
    COUNT(br.id) AS total_borrows,
    COUNT(CASE WHEN br.status = 'borrowed' THEN 1 END) AS current_borrows,
    COUNT(CASE WHEN br.status = 'returned' THEN 1 END) AS returned_borrows,
    COUNT(CASE WHEN br.status = 'overdue' THEN 1 END) AS overdue_borrows
FROM books b
LEFT JOIN borrow_records br ON b.id = br.book_id
GROUP BY b.id, b.title, b.author;

-- 创建视图：借阅记录详情视图
CREATE VIEW borrow_record_details AS
SELECT 
    br.id,
    br.book_id,
    b.title AS book_title,
    b.author AS book_author,
    br.borrower_name,
    br.borrower_phone,
    br.borrow_date,
    br.return_date,
    br.expected_return_date,
    br.status,
    CASE 
        WHEN br.status = 'borrowed' AND br.expected_return_date < CURDATE() THEN 'overdue'
        ELSE br.status
    END AS actual_status,
    DATEDIFF(CURDATE(), br.expected_return_date) AS overdue_days,
    br.created_at
FROM borrow_records br
JOIN books b ON br.book_id = b.id;

-- 插入示例数据
INSERT INTO categories (name, description) VALUES
('计算机', '计算机科学与技术相关书籍'),
('文学', '文学作品和小说'),
('科学', '自然科学和应用科学'),
('历史', '历史文献和研究');

INSERT INTO books (title, author, isbn, category_id, price, stock_quantity, total_quantity) VALUES
('Python编程：从入门到实践', '埃里克·马瑟斯', '9787115428028', 1, 89.00, 5, 5),
('红楼梦', '曹雪芹', '9787020002207', 2, 45.00, 3, 3),
('时间简史', '史蒂芬·霍金', '9787535765376', 3, 42.00, 2, 2),
('明朝那些事儿', '当年明月', '9787505715660', 4, 35.00, 4, 4); 