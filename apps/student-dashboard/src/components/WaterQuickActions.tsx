import { useState } from 'react';
import './WaterQuickActions.css';

interface WaterQuickActionsProps {
  onAdd: (amount: number) => void;
  disabled?: boolean;
}

const QUICK_AMOUNTS = [100, 200, 300, 500];

export default function WaterQuickActions({ onAdd, disabled }: WaterQuickActionsProps) {
  const [customAmount, setCustomAmount] = useState('');

  const handleCustom = () => {
    const amount = parseInt(customAmount, 10);
    if (amount > 0 && amount <= 2000) {
      onAdd(amount);
      setCustomAmount('');
    }
  };

  return (
    <div className="water-actions">
      <div className="water-actions__quick">
        {QUICK_AMOUNTS.map((amount) => (
          <button
            key={amount}
            className="water-btn"
            onClick={() => onAdd(amount)}
            disabled={disabled}
          >
            <span className="water-btn__icon">💧</span>
            <span className="water-btn__amount">+{amount}ml</span>
          </button>
        ))}
      </div>
      <div className="water-actions__custom">
        <input
          type="number"
          value={customAmount}
          onChange={(e) => setCustomAmount(e.target.value)}
          placeholder="自定义 ml"
          min="10"
          max="2000"
          step="10"
        />
        <button
          className="btn btn-primary"
          onClick={handleCustom}
          disabled={disabled || !customAmount}
        >
          添加
        </button>
      </div>
    </div>
  );
}
