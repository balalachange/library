@echo off
echo 启动图书管理系统...
echo.

echo 检查虚拟环境...
if not exist "library_venv" (
    echo 错误：虚拟环境不存在，请先运行 setup_env.bat
    pause
    exit /b 1
)

echo 激活虚拟环境...
call library_venv\Scripts\activate

echo 检查配置文件...
findstr "your_password" config.py >nul
if %errorlevel%==0 (
    echo 警告：请先修改 config.py 中的数据库密码！
    echo 当前配置：MYSQL_PASSWORD = 'your_password'
    echo 请将其修改为您的实际MySQL密码
    pause
)

echo 启动Flask应用...
echo 浏览器将自动打开 http://localhost:5000
echo 按 Ctrl+C 停止应用
echo.

python app.py 