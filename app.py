from flask import Flask, render_template, request, jsonify, redirect, url_for, flash
from flask_sqlalchemy import SQLAlchemy
import pymysql
from config import Config
from datetime import datetime, timedelta

# 初始化Flask应用
app = Flask(__name__)
app.config.from_object(Config)

# 初始化数据库
db = SQLAlchemy(app)

# 获取原始数据库连接,执行存储过程
def get_db_connection():
    return pymysql.connect(
        host=Config.MYSQL_HOST,
        port=Config.MYSQL_PORT,
        user=Config.MYSQL_USER,
        password=Config.MYSQL_PASSWORD,
        database=Config.MYSQL_DB,
        charset='utf8mb4'

    )

# 数据库模型定义
class Category(db.Model):
    __tablename__ = 'categories'
    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.String(100), nullable=False, unique=True)
    description = db.Column(db.Text)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)
    
    books = db.relationship('Book', backref='category', lazy=True)

class Book(db.Model):
    __tablename__ = 'books'
    id = db.Column(db.Integer, primary_key=True)
    title = db.Column(db.String(200), nullable=False)
    author = db.Column(db.String(100), nullable=False)
    isbn = db.Column(db.String(20), unique=True)
    category_id = db.Column(db.Integer, db.ForeignKey('categories.id'))
    price = db.Column(db.Numeric(10, 2))
    stock_quantity = db.Column(db.Integer, default=0)
    total_quantity = db.Column(db.Integer, default=0)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)
    updated_at = db.Column(db.DateTime, default=datetime.utcnow, onupdate=datetime.utcnow)

class BorrowRecord(db.Model):
    __tablename__ = 'borrow_records'
    id = db.Column(db.Integer, primary_key=True)
    book_id = db.Column(db.Integer, db.ForeignKey('books.id'), nullable=False)
    borrower_name = db.Column(db.String(100), nullable=False)
    borrower_phone = db.Column(db.String(20))
    borrow_date = db.Column(db.Date, nullable=False)
    return_date = db.Column(db.Date)
    expected_return_date = db.Column(db.Date, nullable=False)
    status = db.Column(db.Enum('borrowed', 'returned', 'overdue'), default='borrowed')
    created_at = db.Column(db.DateTime, default=datetime.utcnow)
    
    book = db.relationship('Book', backref='borrow_records')

# 路由定义
@app.route('/')
def index():
    """首页 - 显示图书列表"""
    return render_template('index.html')

@app.route('/books')
def books():
    """图书管理页面"""
    # 使用视图查询图书详细信息（操作4：含有视图的查询操作）
    connection = get_db_connection()
    try:
        with connection.cursor(pymysql.cursors.DictCursor) as cursor:
            cursor.execute("SELECT * FROM book_details ORDER BY id")
            books_data = cursor.fetchall()
            
            cursor.execute("SELECT * FROM categories")
            categories_data = cursor.fetchall()
    finally:
        connection.close()
    
    return render_template('books.html', books=books_data, categories=categories_data)

@app.route('/api/books', methods=['GET'])
def api_get_books():
    """API：获取图书列表（使用视图）"""
    connection = get_db_connection()
    try:
        with connection.cursor(pymysql.cursors.DictCursor) as cursor:
            cursor.execute("SELECT * FROM book_details ORDER BY id")
            books_data = cursor.fetchall()
            return jsonify(books_data)
    finally:
        connection.close()

@app.route('/api/books', methods=['POST'])
def api_add_book():
    """API：添加图书（操作2：触发器控制下的添加操作）"""
    data = request.get_json()
    
    try:
        connection = get_db_connection()
        with connection.cursor() as cursor:
            # 插入图书，触发器会自动记录库存日志
            sql = """
            INSERT INTO books (title, author, isbn, category_id, price, stock_quantity, total_quantity)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
            """
            cursor.execute(sql, (
                data['title'],
                data['author'],
                data['isbn'],
                data['category_id'],
                data['price'],
                data['stock_quantity'],
                data['stock_quantity']  # total_quantity初始等于stock_quantity
            ))
            connection.commit()
            
        connection.close()
        return jsonify({'success': True, 'message': '图书添加成功，触发器已自动记录库存日志'})
    except Exception as e:
        return jsonify({'success': False, 'message': f'添加失败：{str(e)}'})

@app.route('/api/books/<int:book_id>', methods=['PUT'])
def api_update_book(book_id):
    """API：更新图书（操作3：存储过程控制下的更新操作）"""
    data = request.get_json()
    try:
        connection = get_db_connection()
        with connection.cursor() as cursor:
            # 调用存储过程更新图书信息
            cursor.callproc('UpdateBookInfo', [
                book_id,
                data['title'],
                data['author'],
                data['price'],
                data['category_id']
            ])
            connection.commit()
        connection.close()
        return jsonify({'success': True, 'message': '图书信息更新成功'})
    except Exception as e:
        return jsonify({'success': False, 'message': f'更新失败：{str(e)}'})

@app.route('/api/books/<int:book_id>', methods=['DELETE'])
def api_delete_book(book_id):
    """API：删除图书（操作1：事务应用的删除操作）"""
    try:
        connection = get_db_connection()
        with connection.cursor(pymysql.cursors.DictCursor) as cursor:
            # 开始事务
            connection.begin()
            try:
                # 检查是否有未归还的借阅记录
                cursor.execute(
                    "SELECT COUNT(*) as count FROM borrow_records WHERE book_id = %s AND status = 'borrowed'",
                    (book_id,)
                )
                result = cursor.fetchone()
                if result['count'] > 0:
                    raise Exception("该图书还有未归还的借阅记录，无法删除")
                # 删除相关的借阅记录
                cursor.execute("DELETE FROM borrow_records WHERE book_id = %s", (book_id,))
                # 删除库存日志
                cursor.execute("DELETE FROM stock_logs WHERE book_id = %s", (book_id,))
                # 删除图书
                cursor.execute("DELETE FROM books WHERE id = %s", (book_id,))
                # 提交事务
                connection.commit()
            except Exception as e:
                # 回滚事务
                connection.rollback()
                raise e
        connection.close()
        return jsonify({'success': True, 'message': '图书删除成功'})
    except Exception as e:
        return jsonify({'success': False, 'message': f'删除失败：{str(e)}'})

@app.route('/borrow')
def borrow():
    """借阅管理页面"""
    connection = get_db_connection()
    try:
        with connection.cursor(pymysql.cursors.DictCursor) as cursor:
            # 获取可借阅的图书
            cursor.execute("SELECT * FROM book_details WHERE stock_quantity > 0")
            available_books = cursor.fetchall()
            
            # 获取借阅统计
            cursor.execute("SELECT * FROM borrow_statistics ORDER BY total_borrows DESC")
            borrow_stats = cursor.fetchall()
    finally:
        connection.close()
    
    return render_template('borrow.html', available_books=available_books, borrow_stats=borrow_stats)

@app.route('/api/borrow', methods=['POST'])
def api_borrow_book():
    """API：借阅图书（使用存储过程）"""
    data = request.get_json()
    
    try:
        connection = get_db_connection()
        with connection.cursor() as cursor:
            # 调用借阅存储过程
            cursor.callproc('BorrowBook', [
                data['book_id'],
                data['borrower_name'],
                data['borrower_phone'],
                data.get('expected_days', 30)  # 默认30天
            ])
            connection.commit()
            
        connection.close()
        return jsonify({'success': True, 'message': '借阅成功'})
    except Exception as e:
        return jsonify({'success': False, 'message': f'借阅失败：{str(e)}'})

@app.route('/records')
def records():
    """借阅记录管理页面"""
    connection = get_db_connection()
    try:
        with connection.cursor(pymysql.cursors.DictCursor) as cursor:
            # 使用视图获取借阅记录详情
            cursor.execute("SELECT * FROM borrow_record_details ORDER BY created_at DESC")
            borrow_records = cursor.fetchall()
    finally:
        connection.close()
    
    return render_template('records.html', borrow_records=borrow_records)

@app.route('/api/return/<int:record_id>', methods=['POST'])
def api_return_book(record_id):
    """API：归还图书（使用存储过程）"""
    try:
        connection = get_db_connection()
        with connection.cursor() as cursor:
            # 调用归还存储过程
            cursor.callproc('ReturnBook', [record_id])
            connection.commit()
            
        connection.close()
        return jsonify({'success': True, 'message': '图书归还成功'})
    except Exception as e:
        return jsonify({'success': False, 'message': f'归还失败：{str(e)}'})

@app.route('/statistics')
def statistics():
    """统计页面"""
    connection = get_db_connection()
    try:
        with connection.cursor(pymysql.cursors.DictCursor) as cursor:
            # 使用视图获取借阅统计
            cursor.execute("SELECT * FROM borrow_statistics ORDER BY total_borrows DESC")
            borrow_stats = cursor.fetchall()
            
            # 获取库存日志
            cursor.execute("""
                SELECT sl.*, b.title as book_title 
                FROM stock_logs sl 
                JOIN books b ON sl.book_id = b.id 
                ORDER BY sl.operation_time DESC 
                LIMIT 20
            """)
            stock_logs = cursor.fetchall()
    finally:
        connection.close()
    
    return render_template('statistics.html', borrow_stats=borrow_stats, stock_logs=stock_logs)

@app.route('/api/categories')
def api_get_categories():
    """API：获取分类列表"""
    categories = Category.query.all()
    return jsonify([{
        'id': cat.id,
        'name': cat.name,
        'description': cat.description
    } for cat in categories])

if __name__ == '__main__':
    app.run(debug=True, host='0.0.0.0', port=5000) 
    #修改处2
    #再次修改
    #修改