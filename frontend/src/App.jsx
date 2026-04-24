import { useState } from "react";

const API_BASE = import.meta.env.VITE_API_BASE || "";

const choices = [
  { value: "BJP", label: "BJP" },
  { value: "Congress", label: "Congress" },
  { value: "Other", label: "Other" },
];

export default function App() {
  const [step, setStep] = useState(1);
  const [name, setName] = useState("");
  const [age, setAge] = useState("");
  const [email, setEmail] = useState("");
  const [state, setState] = useState("");
  const [city, setCity] = useState("");
  const [country, setCountry] = useState("");
  const [vote, setVote] = useState("BJP");
  const [error, setError] = useState(null);
  const [loading, setLoading] = useState(false);

  const canNext =
    name.trim() &&
    email.trim() &&
    state.trim() &&
    city.trim() &&
    country.trim() &&
    age !== "" &&
    Number.isInteger(Number(age)) &&
    Number(age) >= 1;

  async function handleSubmit(e) {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const res = await fetch(`${API_BASE}/api/surveys`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          name: name.trim(),
          age: parseInt(age, 10),
          email: email.trim(),
          state: state.trim(),
          city: city.trim(),
          country: country.trim(),
          vote,
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        throw new Error(data.error || "Something went wrong.");
      }
      setStep(3);
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  if (step === 3) {
    return (
      <div className="card success">
        <h1>Thank you</h1>
        <p className="sub">Your response has been recorded.</p>
      </div>
    );
  }

  return (
    <div className="card">
      {step === 1 ? (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            if (canNext) setStep(2);
          }}
        >
          <h1>Your details</h1>
          <p className="sub">We need this before the survey question.</p>
          {error && <div className="error">{error}</div>}
          <label htmlFor="name">Name</label>
          <input
            id="name"
            type="text"
            autoComplete="name"
            value={name}
            onChange={(e) => setName(e.target.value)}
            required
          />
          <label htmlFor="age">Age</label>
          <input
            id="age"
            type="number"
            min={1}
            max={150}
            value={age}
            onChange={(e) => setAge(e.target.value)}
            required
          />
          <label htmlFor="email">Email</label>
          <input
            id="email"
            type="email"
            autoComplete="email"
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            required
          />
          <label htmlFor="state">State / province</label>
          <input
            id="state"
            type="text"
            autoComplete="address-level1"
            value={state}
            onChange={(e) => setState(e.target.value)}
            required
          />
          <label htmlFor="city">City</label>
          <input
            id="city"
            type="text"
            autoComplete="address-level2"
            value={city}
            onChange={(e) => setCity(e.target.value)}
            required
          />
          <label htmlFor="country">Country</label>
          <input
            id="country"
            type="text"
            autoComplete="country-name"
            value={country}
            onChange={(e) => setCountry(e.target.value)}
            required
          />
          <button type="submit" disabled={!canNext}>
            Continue
          </button>
        </form>
      ) : (
        <form onSubmit={handleSubmit}>
          <h1>2019 election</h1>
          <p className="sub">Who will win the 2019 election?</p>
          {error && <div className="error">{error}</div>}
          <fieldset>
            <legend>Your prediction</legend>
            <div className="options">
              {choices.map((c) => (
                <label key={c.value}>
                  <input
                    type="radio"
                    name="vote"
                    value={c.value}
                    checked={vote === c.value}
                    onChange={() => setVote(c.value)}
                  />
                  {c.label}
                </label>
              ))}
            </div>
          </fieldset>
          <button type="button" onClick={() => setStep(1)} style={backBtn}>
            Back
          </button>
          <button type="submit" disabled={loading}>
            {loading ? "Submitting…" : "Submit"}
          </button>
        </form>
      )}
    </div>
  );
}

const backBtn = {
  width: "100%",
  marginBottom: "0.5rem",
  padding: "0.5rem",
  background: "transparent",
  color: "#475569",
  border: "1px solid #cbd5e1",
  borderRadius: "8px",
  fontSize: "0.95rem",
  cursor: "pointer",
};
