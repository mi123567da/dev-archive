import './StatCard.css';

interface StatCardProps {
  title: string;
  value: string | number;
  unit?: string;
  subtitle?: string;
  icon?: string;
  color?: string;
  onClick?: () => void;
}

export default function StatCard({ title, value, unit, subtitle, icon, color, onClick }: StatCardProps) {
  const cardContent = (
    <>
      <div className="stat-card__header">
        {icon && <span className="stat-card__icon">{icon}</span>}
        <span className="stat-card__title">{title}</span>
      </div>
      <div className="stat-card__body">
        <span className="stat-card__value">{value}</span>
        {unit && <span className="stat-card__unit">{unit}</span>}
      </div>
      {subtitle && <div className="stat-card__subtitle">{subtitle}</div>}
    </>
  );

  if (onClick) {
    return (
      <button
        type="button"
        className="stat-card stat-card--clickable"
        style={color ? { borderLeftColor: color } : undefined}
        onClick={onClick}
      >
        {cardContent}
      </button>
    );
  }

  return (
    <div
      className="stat-card"
      style={color ? { borderLeftColor: color } : undefined}
    >
      {cardContent}
    </div>
  );
}
