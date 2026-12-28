// The only file that sends requests to the backend.

class ApiError extends Error {
  constructor(describe) {
    super(describe());
    this.describe = describe;
  }
}

function errorText(status, body) {
  const detail = body ? body.detail : null;
  if (detail && Array.isArray(detail.missing)) return missingText(detail.missing);
  if (detail && detail.rejected) return rejectedText(detail.rejected);
  if (status === 404) return tr("Запись не найдена. Запустите расчёт заново.", "Record not found. Run the calculation again.");
  if (status === 422) return tr("Неверный формат данных. Проверьте файл и поля формы.", "Wrong data format. Check the file and the form fields.");
  return tr(`Ошибка сервера (код ${status}). Проверьте, что в файле только числа.`, `Server error (code ${status}). Check that the file has only numbers.`);
}

async function request(path, options = {}) {
  let response;
  try {
    response = await fetch(`/api${path}`, options);
  } catch (error) {
    throw new ApiError(() => tr("Сервер недоступен. Проверьте, что бэкенд запущен.", "The server is unavailable. Check that the backend is running."));
  }

  let body = null;
  try {
    body = await response.json();
  } catch (error) {
    body = null;
  }

  if (!response.ok) throw new ApiError(() => errorText(response.status, body));
  if (body === null) throw new ApiError(() => tr("Сервер прислал непонятный ответ.", "The server sent an unreadable response."));
  return body;
}

function post(path, data) {
  return request(path, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(data),
  });
}

const api = {
  scenarios: () => request("/scenarios"),
  scenario: (name) => request(`/scenarios/${encodeURIComponent(name)}`),
  runScenario: (name) => request(`/scenarios/${encodeURIComponent(name)}/run`, { method: "POST" }),
  runFacility: (facility) => post("/runs", facility),
  runCsv: (data) => post("/runs/csv", data),
  applyLimits: (runId, limits) => post(`/runs/${runId}/limits`, limits),
  decide: (runId, decision) => post(`/runs/${runId}/decision`, { decision }),
};
