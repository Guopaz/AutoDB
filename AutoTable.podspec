Pod::Spec.new do |s|
  s.name             = 'AutoTable'
  s.version          = '0.0.1'
  s.summary          = 'An easy way to use GRDB'

  s.description      = <<-DESC
  swift macro and encapsulation for GRDB
                       DESC

  s.author           = { 'zhouxing' => 'zhouxing@kanzhun.com' }
  s.homepage         = 'https://github.com/MeeBoss-Tech/autotable'
  s.source           = { :git => 'git@github.com:MeeBoss-Tech/autotable.git', :tag => s.version.to_s }

  s.ios.deployment_target = '13.0'
  
  s.license      = { :type => "MIT", :file => "LICENSE" }

  # ========= AutoTableMacros 子库 =========
  # 注意：必须先定义 AutoTableMacros，因为 AutoDB 依赖它
  s.subspec 'AutoTableMacros' do |m|
    # 暴露宏定义文件（协议、枚举、结构体等）
    m.source_files = 'AutoTableMacros/Sources/AutoTable/**/*.swift'

    # 保留 SwiftPM 结构
    m.preserve_paths = [
      'AutoTableMacros/Package.swift',
      'AutoTableMacros/Sources',
      'AutoTableMacros/Tests'
    ]

    # 构建宏插件
    # 注意：符号链接的创建在 Podfile 的 post_install hook 中处理
    script = <<-SCRIPT
      set -e
      
      # 通过符号链接，本地和远程依赖都使用统一路径
      # $PODS_ROOT/AutoTable/AutoTableMacros
      macro_root="$PODS_ROOT/AutoTable/AutoTableMacros"
      
      # 检查路径是否存在
      if [ ! -d "$macro_root" ]; then
        echo "⚠️  Warning: AutoTableMacros not found at $macro_root"
        echo "   This might be the first build. Trying alternative paths..."
        
        # 尝试远程依赖路径
        if [ -d "$PODS_TARGET_SRCROOT/AutoTableMacros" ]; then
          macro_root="$PODS_TARGET_SRCROOT/AutoTableMacros"
          echo "   Found at: $macro_root (remote)"
        # 尝试本地开发路径
        elif [ -d "$PODS_ROOT/../AutoTableMacros" ]; then
          macro_root="$PODS_ROOT/../AutoTableMacros"
          echo "   Found at: $macro_root (local)"
        else
          echo "❌ Error: Cannot find AutoTableMacros"
          exit 1
        fi
      fi
      
      # 获取当前系统架构
      arch=$(uname -m)
      if [[ "$arch" == "arm64" ]]; then
        triple="arm64-apple-macosx"
      else
        triple="x86_64-apple-macosx"
      fi
      
      # 构建宏插件
      build_path="$macro_root/.build"
      arch_release_path="$build_path/$triple/release"
      target_binary="$arch_release_path/AutoTableMacros"
      
      # 检查宏插件是否已存在且可执行
      if [ -f "$target_binary" ] && [ -x "$target_binary" ]; then
        echo "✅ Macro plugin ready at: $target_binary"
      else
        echo "📦 Building AutoTable macro plugin for $triple..."
        
        # 构建宏插件（为 macOS 构建，因为宏在编译时运行在 macOS 上）
        env -i PATH="$PATH" "$SHELL" -l -c \
          "cd '$macro_root' && swift build -c release --triple $triple"
        
        # 检查构建产物
        if [ -f "$arch_release_path/AutoTableMacros-tool" ]; then
          # 复制到标准位置
          cp "$arch_release_path/AutoTableMacros-tool" "$target_binary"
          chmod +x "$target_binary"
          echo "✅ Macro plugin built successfully"
        else
          echo "❌ Error: Macro plugin binary not found"
          exit 1
        fi
      fi
    SCRIPT

    m.script_phase = {
      :name => 'Build AutoTable macro plugin',
      :script => script,
      :execution_position => :before_compile
    }

    # 宏插件注入 Swift 编译器
    # 通过上面的脚本，本地和远程依赖都使用统一的路径：${PODS_ROOT}/AutoTable/AutoTableMacros
    # 配置 arm64 和 x86_64 两种架构，确保在不同架构的Mac上都能工作
    macro_arm64 = '${PODS_ROOT}/AutoTable/AutoTableMacros/.build/arm64-apple-macosx/release/AutoTableMacros#AutoTableMacros'
    macro_x86 = '${PODS_ROOT}/AutoTable/AutoTableMacros/.build/x86_64-apple-macosx/release/AutoTableMacros#AutoTableMacros'
    
    swift_flags = "$(inherited) -Xfrontend -load-plugin-executable -Xfrontend #{macro_arm64} -Xfrontend -load-plugin-executable -Xfrontend #{macro_x86}"
    
    m.pod_target_xcconfig = {
      'OTHER_SWIFT_FLAGS' => swift_flags
    }

    m.user_target_xcconfig = {
      'OTHER_SWIFT_FLAGS' => swift_flags
    }
  end

  # ========= AutoDB 子库 =========
  # 注意：必须放在 AutoTableMacros 之后，因为它依赖宏
  s.subspec 'AutoDB' do |rt|
    rt.source_files = 'AutoDB/**/*.{swift}'
    rt.dependency 'GRDB.swift/SQLCipher'
    rt.dependency 'AutoTable/AutoTableMacros'  # 依赖宏子库
  end
end