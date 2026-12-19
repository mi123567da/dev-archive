using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Threading.Tasks;

namespace C_sharp学习
{
    class Program
    {
        static void Main(string[] args)
        {
            try
            {
                //输入信息
                Console.WriteLine("请输入您的出生年份（例如：1998）：");
                string userYear = Console.ReadLine();
                //计算
                int currentYear = 2026;
                int userYearInt = Convert.ToInt32(userYear);
                int age = currentYear - userYearInt;
                //输出
                Console.WriteLine("时光飞逝，原来你今年已经" + age + " 岁了！");
                
            }
            catch
            {
                Console.WriteLine("诶呀，请输入正确的纯数字格式哦");
            }
            Console.WriteLine("按下任意键结束");
            Console.ReadKey();
        }
    }
}
