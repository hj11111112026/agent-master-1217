@echo off
chcp 936 >nul 2>nul
setlocal EnableDelayedExpansion
cd /d "%~dp0"

set "ROOT=%CD%"
set "VENV=%ROOT%\.venv"
set "PY=%VENV%\Scripts\python.exe"
REM 与 Python 控制台输出页一致，避免中文显示乱码
set "PYTHONIOENCODING=gbk"

echo ================================================
echo   辰光 Agent 平台 - 一键启动
echo   数据库: SQLite    缓存: fakeredis  (无需 Docker)
echo ================================================
echo.

REM ==================== 1. Python 环境 ====================
echo [1/5] 检查 Python 环境 ...

REM 优先选用 py 启动器中的 3.13/3.12/3.11；找不到再退回任意可用版本。
set "SYS_PY="
for %%V in (3.13 3.12 3.11 3.10) do (
    if not defined SYS_PY (
        py -%%V -c "import sys" >nul 2>&1
        if not errorlevel 1 set "SYS_PY=py -%%V"
    )
)
if not defined SYS_PY (
    where python >nul 2>&1
    if not errorlevel 1 set "SYS_PY=python"
)
if not defined SYS_PY (
    where py >nul 2>&1
    if not errorlevel 1 set "SYS_PY=py -3"
)

if not defined SYS_PY (
    echo.
    echo [错误] 未检测到 Python，请安装 Python 3.13 或以上版本。
    echo        下载地址: https://www.python.org/downloads/
    echo        安装时请勾选 "Add Python to PATH"。
    echo.
    pause
    exit /b 1
)

for /f "delims=" %%P in ('%SYS_PY% -c "import sys;print(sys.version.split()[0])"') do set "SYS_PY_VER=%%P"
echo       检测到系统 Python !SYS_PY_VER! (!SYS_PY!)

REM 虚拟环境若由其它机器（或其它版本 Python）创建，其 python.exe 指向的
REM 原解释器路径可能已失效，仅判断文件是否存在不够，必须实际运行一次校验。
set "VENV_OK=0"
if exist "%PY%" (
    "%PY%" -c "import sys" >nul 2>&1
    if not errorlevel 1 set "VENV_OK=1"
)

if "%VENV_OK%"=="0" (
    if exist "%VENV%" (
        echo       检测到无效虚拟环境（可能由其它机器拷贝而来），正在重建 .venv ...
        rmdir /s /q "%VENV%"
        if exist "%VENV%" (
            echo.
            echo [错误] 无法删除旧的 .venv 目录，请手动删除后重试。
            pause
            exit /b 1
        )
    ) else (
        echo       首次运行，正在创建虚拟环境 .venv ...
    )
    %SYS_PY% -m venv "%VENV%"
    if errorlevel 1 (
        echo.
        echo [错误] 虚拟环境创建失败，请确认 Python 安装完整。
        pause
        exit /b 1
    )
    echo       虚拟环境创建完成
) else (
    echo       虚拟环境已就绪
)

REM ==================== 2. 后端依赖 ====================
echo [2/5] 检查后端依赖 ...
REM 自检清单需与 requirements.txt 中后端启动必需的包保持一致，遗漏会导致
REM 后端启动即崩溃（例如缺少 minio 时 main.py 导入失败）。
"%PY%" -c "import fastapi, uvicorn, aiosqlite, fakeredis, alembic, sqlalchemy, minio" >nul 2>&1
if errorlevel 1 (
    echo       正在安装后端依赖，首次运行可能需要几分钟 ...
    "%PY%" -m pip install -r requirements.txt
    if errorlevel 1 (
        echo.
        echo [错误] 依赖安装失败。常见原因：
        echo        1. 当前 Python 版本过新，部分含 C 扩展的包缺少预编译 wheel，
        echo           会尝试本地编译并因缺少 MSVC 而失败；建议改用 Python 3.13。
        echo        2. 网络较慢，可切换国内镜像源后重试：
        echo           pip config set global.index-url https://pypi.tuna.tsinghua.edu.cn/simple
        echo.
        pause
        exit /b 1
    )
)
echo       后端依赖检查通过

REM ==================== 3. 数据库 ====================
echo [3/5] 准备数据库 ...
"%PY%" bootstrap_db.py
if errorlevel 1 (
    echo.
    echo [错误] 数据库初始化失败，请查看上方日志。
    pause
    exit /b 1
)

REM ==================== 4. 前端依赖 ====================
echo [4/5] 检查前端依赖 ...
if not exist "%ROOT%\app\node_modules" (
    echo       首次运行，正在安装 npm 依赖，请耐心等待 ...
    pushd "%ROOT%\app"
    call npm.cmd install
    popd
    if errorlevel 1 (
        echo.
        echo [错误] npm 依赖安装失败，请确认已安装 Node.js 18 或以上版本。
        pause
        exit /b 1
    )
) else (
    echo       前端依赖已就绪
)

REM ==================== 5. 启动服务 ====================
echo [5/5] 启动服务 ...

call :port_busy 8080
if "!BUSY!"=="1" (
    echo       端口 8080 已被占用，跳过后端启动（可能已在运行中）
) else (
    start "辰光Agent-后端 8080" cmd /k "cd /d ""%ROOT%"" && ""%PY%"" -m uvicorn src.main:app --host 127.0.0.1 --port 8080"
    echo       后端已启动 ...
)

call :port_busy 5173
if "!BUSY!"=="1" (
    echo       端口 5173 已被占用，跳过前端启动（可能已在运行中）
) else (
    start "辰光Agent-前端 5173" cmd /k "cd /d ""%ROOT%\app"" && npm.cmd run dev"
    echo       前端已启动 ...
)

echo.
echo       等待服务就绪 ...
"%PY%" wait_ready.py 120
set "READY=!ERRORLEVEL!"

echo.
echo ================================================
echo   后端 API 文档: http://localhost:8080/docs
echo   健康检查:      http://localhost:8080/health
echo   前端界面:      http://localhost:5173
echo   默认账号:      admin / 123456
echo.
if "!READY!"=="0" (
    echo   启动完成，正在打开浏览器 ...
    start "" "http://localhost:5173"
) else (
    echo   部分服务未能就绪，请查看对应服务窗口中打出的日志排查。
)
echo.
echo   停止服务: 直接关闭对应服务窗口即可
echo ================================================
echo.
pause
exit /b 0

REM ==================== 子程序：检查端口占用 ====================
:port_busy
set "BUSY=0"
netstat -ano | findstr /R /C:":%~1 .*LISTENING" >nul 2>&1
if not errorlevel 1 set "BUSY=1"
exit /b 0
