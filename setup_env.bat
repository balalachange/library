@echo off
echo 创建Python虚拟环境...
python -m venv library_venv

echo 激活虚拟环境...
call library_venv\Scripts\activate

echo 配置清华镜像源...
pip config set global.index-url https://pypi.tuna.tsinghua.edu.cn/simple

echo 安装依赖包...
pip install -r requirements.txt

echo 环境设置完成！
pause 