function run_student_batch()
% 批处理执行 7 个学生脚本，生成全部 wav 和 fig_task1..7.png
rootDir = fileparts(fileparts(fileparts(mfilename('fullpath'))));
shimDir = fullfile(rootDir, 'work', 'batch_shim');
codeDir = fullfile(rootDir, 'work', 'student_code');
outDir  = fullfile(rootDir, 'outputs');
logFile = fullfile(rootDir, 'work', 'student_run.log');

addpath(shimDir, '-begin');
pause('off');
set(0, 'DefaultFigureVisible', 'off');
set(0, 'DefaultAxesFontName', 'Microsoft YaHei');
set(0, 'DefaultTextFontName', 'Microsoft YaHei');

if exist(logFile, 'file') == 2
    delete(logFile);
end
diary(logFile);
cd(outDir);

tasks = {'task1_tone', 'task2_read_music', 'task3_dtmf', 'task4_audio_info', ...
         'task5_clip', 'task6_mix', 'task7_melody'};

for k = 1:numel(tasks)
    close all;
    fprintf('\n=== 运行 %s ===\n', tasks{k});
    run_isolated(fullfile(codeDir, [tasks{k} '.m']));
    fig = gcf;
    set(fig, 'Color', 'w', 'Position', [100 100 1000 680]);
    outPng = fullfile(outDir, sprintf('fig_task%d.png', k));
    exportgraphics(fig, outPng, 'Resolution', 200);
    fprintf('已保存截图：%s\n', outPng);
end

close all;
diary off;
fprintf('\n全部 7 个学生脚本运行完成。\n');
end

function run_isolated(scriptPath)
% 在当前工作目录(outputs/)下按独立函数作用域执行脚本代码，避免切目录或清空外层变量
code = fileread(scriptPath);
eval(code);
end
