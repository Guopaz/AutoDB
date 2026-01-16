platform :ios, '13.0'

use_frameworks! linkage: :static

target 'AutoTableDemo' do
  # 使用 AutoDB（会自动引入 AutoTableMacros）
  pod 'AutoTable/AutoDB', :path => './'
  
  # 或者分别引入
  # pod 'AutoTable/AutoTableMacros', :path => './'
  # pod 'AutoTable/AutoDB', :path => './'
end

# Post install hook：为本地开发创建符号链接
post_install do |installer|
  puts "🔧 Running AutoTable post-install setup..."
  
  pods_root = installer.sandbox.root
  autotable_dir = File.join(pods_root, 'AutoTable')
  
  # 检测是否是本地路径依赖
  # 本地开发时，AutoTableMacros 在项目根目录
  # 远程依赖时，会在 Pods/AutoTable/ 目录下
  workspace_root = File.dirname(pods_root)
  local_macro_path = File.join(workspace_root, 'AutoTableMacros')
  
  if File.directory?(local_macro_path)
    # 本地开发模式
    puts "   📍 Detected LOCAL development mode"
    puts "      Local macro path: #{local_macro_path}"
    
    # 创建 Pods/AutoTable 目录
    FileUtils.mkdir_p(autotable_dir) unless File.directory?(autotable_dir)
    
    # 创建符号链接
    symlink_target = File.join(autotable_dir, 'AutoTableMacros')
    
    if File.symlink?(symlink_target)
      current_target = File.readlink(symlink_target)
      if current_target != local_macro_path
        puts "   🔗 Updating symlink..."
        File.delete(symlink_target)
        File.symlink(local_macro_path, symlink_target)
      else
        puts "   ✅ Symlink already exists and is correct"
      end
    elsif !File.exist?(symlink_target)
      puts "   🔗 Creating symlink for local development..."
      File.symlink(local_macro_path, symlink_target)
      puts "      #{symlink_target} -> #{local_macro_path}"
    end
    
    # 构建宏插件
    puts "   📦 Building macro plugin..."
    arch = `uname -m`.strip
    triple = arch == 'arm64' ? 'arm64-apple-macosx' : 'x86_64-apple-macosx'
    
    build_path = File.join(local_macro_path, '.build', triple, 'release')
    target_binary = File.join(build_path, 'AutoTableMacros')
    
    if File.exist?(target_binary) && File.executable?(target_binary)
      puts "      ✅ Macro plugin already exists"
    else
      puts "      Building for #{triple}..."
      Dir.chdir(local_macro_path) do
        system("swift build -c release --triple #{triple}")
      end
      
      # 检查并复制构建产物
      tool_binary = File.join(build_path, 'AutoTableMacros-tool')
      if File.exist?(tool_binary)
        FileUtils.cp(tool_binary, target_binary)
        FileUtils.chmod(0755, target_binary)
        puts "      ✅ Macro plugin built successfully"
      else
        puts "      ⚠️  Warning: Macro plugin binary not found"
      end
    end
  else
    # 远程依赖模式
    puts "   📍 Detected REMOTE dependency mode"
    puts "   ✅ No additional setup needed"
  end
  
  puts "✅ AutoTable post-install completed"
end