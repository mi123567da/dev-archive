
using System;

namespace Experiment5
{
    // ==========================
    // 任务1：基础继承与 base 关键字
    // ==========================
    class Person
    {
        protected string name;
        protected int age;

        public Person(string name, int age)
        {
            this.name = name;
            this.age = age;
        }

        public void ShowInfo()
        {
            Console.WriteLine($"姓名：{name}，年龄：{age}");
        }
    }

    class Student : Person
    {
        private string stuId;

        public Student(string name, int age, string stuId) : base(name, age)
        {
            this.stuId = stuId;
        }

        public new void ShowInfo()
        {
            base.ShowInfo();
            Console.WriteLine($"学号：{stuId}");
        }
    }


    // ==========================
    // 任务2：成员隐藏 new
    // ==========================
    class AnimalNormal
    {
        public void Cry()
        {
            Console.WriteLine("动物发出叫声");
        }
    }

    class Dog1 : AnimalNormal
    {
        public new void Cry()
        {
            Console.WriteLine("Dog1：汪汪汪");
        }
    }


    // ==========================
    // 任务2：虚方法 virtual 与重写 override
    // ==========================
    class AnimalVirtual
    {
        public virtual void Cry()
        {
            Console.WriteLine("动物发出叫声");
        }
    }

    class Dog2 : AnimalVirtual
    {
        public override void Cry()
        {
            Console.WriteLine("Dog2：汪汪汪");
        }
    }

    class Cat : AnimalVirtual
    {
        public override void Cry()
        {
            Console.WriteLine("Cat：喵喵喵");
        }
    }


    // ==========================
    // 任务3：抽象类与抽象方法
    // ==========================
    abstract class Shape
    {
        public abstract double GetArea();
    }

    class Rectangle : Shape
    {
        private double width;
        private double height;

        public Rectangle(double width, double height)
        {
            this.width = width;
            this.height = height;
        }

        public override double GetArea()
        {
            return width * height;
        }
    }

    class Circle : Shape
    {
        private double radius;

        public Circle(double radius)
        {
            this.radius = radius;
        }

        public override double GetArea()
        {
            return Math.PI * radius * radius;
        }
    }


    // ==========================
    // 任务4：密封类与密封方法
    // ==========================
    class Parent
    {
        public virtual void Test()
        {
            Console.WriteLine("Parent 的 Test 方法");
        }
    }

    class Child : Parent
    {
        public sealed override void Test()
        {
            Console.WriteLine("Child 重写并密封了 Test 方法");
        }
    }

    sealed class FinalClass : Child
    {
        // 下面代码如果取消注释，会出现编译错误：
        // public override void Test()
        // {
        //     Console.WriteLine("尝试重写密封方法");
        // }

        public void FinalMethod()
        {
            Console.WriteLine("FinalClass 是密封类，不能再被继承");
        }
    }

    // 下面代码如果取消注释，会出现编译错误：
    // class SubFinalClass : FinalClass
    // {
    // }


    // ==========================
    // 任务5：接口定义、实现与接口继承
    // ==========================
    interface ICompute
    {
        int Add(int a, int b);
        int Sub(int a, int b);
    }

    interface IMulDiv : ICompute
    {
        int Mul(int a, int b);
        double Div(int a, int b);
    }

    // 两个包含同名方法的接口，用于演示显式接口实现
    interface IPrinterA
    {
        void Print();
    }

    interface IPrinterB
    {
        void Print();
    }

    class Calculator : IMulDiv, IPrinterA, IPrinterB
    {
        public int Add(int a, int b)
        {
            return a + b;
        }

        public int Sub(int a, int b)
        {
            return a - b;
        }

        public int Mul(int a, int b)
        {
            return a * b;
        }

        public double Div(int a, int b)
        {
            if (b == 0)
            {
                Console.WriteLine("除数不能为 0");
                return 0;
            }

            return (double)a / b;
        }

        void IPrinterA.Print()
        {
            Console.WriteLine("IPrinterA 接口中的 Print 方法");
        }

        void IPrinterB.Print()
        {
            Console.WriteLine("IPrinterB 接口中的 Print 方法");
        }
    }


    // ==========================
    // 任务6：综合实验——员工薪资计算系统
    // ==========================
    abstract class Employee
    {
        public string Name { get; set; }
        public string EmpId { get; set; }

        public Employee(string name, string empId)
        {
            Name = name;
            EmpId = empId;
        }

        public abstract double GetSalary();
    }

    class FullEmployee : Employee
    {
        public FullEmployee(string name, string empId) : base(name, empId)
        {
        }

        public override double GetSalary()
        {
            return 6000;
        }
    }

    class PieceEmployee : Employee
    {
        private int pieces;

        public PieceEmployee(string name, string empId, int pieces) : base(name, empId)
        {
            this.pieces = pieces;
        }

        public override double GetSalary()
        {
            return pieces * 50;
        }
    }

    class TempEmployee : Employee
    {
        private int hours;

        public TempEmployee(string name, string empId, int hours) : base(name, empId)
        {
            this.hours = hours;
        }

        public override double GetSalary()
        {
            return hours * 30;
        }
    }


    internal class Program
    {
        static void Main(string[] args)
        {
            Console.WriteLine("========== 任务1：基础继承与 base 关键字 ==========");
            Student student = new Student("学生甲", 20, "SAMPLE-001");
            student.ShowInfo();


            Console.WriteLine("\n========== 任务2：成员隐藏 new ==========");
            Dog1 dog1 = new Dog1();
            dog1.Cry();

            AnimalNormal animal1 = new Dog1();
            animal1.Cry();

            Console.WriteLine("\n========== 任务2：虚方法 virtual 与重写 override ==========");
            AnimalVirtual dog2 = new Dog2();
            AnimalVirtual cat = new Cat();

            dog2.Cry();
            cat.Cry();


            Console.WriteLine("\n========== 任务3：抽象类与抽象方法 ==========");
            // 下面代码如果取消注释，会出现编译错误：
            // Shape shape = new Shape();

            Shape[] shapes =
            {
                new Rectangle(4, 5),
                new Circle(3),
                new Rectangle(2, 6)
            };

            double totalArea = 0;

            foreach (Shape shape in shapes)
            {
                double area = shape.GetArea();
                Console.WriteLine($"图形面积：{area:F2}");
                totalArea += area;
            }

            Console.WriteLine($"所有图形总面积：{totalArea:F2}");


            Console.WriteLine("\n========== 任务4：密封类与密封方法 ==========");
            Child child = new Child();
            child.Test();

            FinalClass finalClass = new FinalClass();
            finalClass.Test();
            finalClass.FinalMethod();


            Console.WriteLine("\n========== 任务5：接口定义、实现与接口继承 ==========");
            Calculator calculator = new Calculator();

            Console.WriteLine($"10 + 5 = {calculator.Add(10, 5)}");
            Console.WriteLine($"10 - 5 = {calculator.Sub(10, 5)}");
            Console.WriteLine($"10 * 5 = {calculator.Mul(10, 5)}");
            Console.WriteLine($"10 / 5 = {calculator.Div(10, 5)}");

            IPrinterA printerA = calculator;
            IPrinterB printerB = calculator;

            printerA.Print();
            printerB.Print();


            Console.WriteLine("\n========== 任务6：多态综合应用 ==========");
            Employee[] employees =
            {
                new FullEmployee("职员1", "E001"),
                new PieceEmployee("职员2", "E002", 120),
                new TempEmployee("职员3", "E003", 80)
            };

            double totalSalary = 0;

            foreach (Employee emp in employees)
            {
                double salary = emp.GetSalary();
                Console.WriteLine($"姓名：{emp.Name}，工号：{emp.EmpId}，类型：{emp.GetType().Name}，当月薪资：{salary} 元");
                totalSalary += salary;
            }

            Console.WriteLine($"所有员工薪资总和：{totalSalary} 元");

            Console.WriteLine("\n程序运行结束。");
        }
    }
}