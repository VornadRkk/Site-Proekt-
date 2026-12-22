import { FormEvent, useEffect, useState } from 'react'
import { Link, Navigate } from 'react-router-dom'
import { authAllowed, authenticate, session, tokenKey, type Session } from '../api/auth'
import PrivacyConsent from '../components/PrivacyConsent'
import { apiRequest, ApiError } from '../api/client'
import AdminPage from './AdminPage'

type Application = { id: string; eventDate: string; status: string }
const statuses: Record<string, string> = { new: 'Новая', inProgress: 'В работе', completed: 'Завершена', rejected: 'Отклонена' }

export default function AccountPage() {
  const [user, setUser] = useState<Session | null>(null)
  const [restoring, setRestoring] = useState(() => authAllowed && Boolean(sessionStorage.getItem(tokenKey)))
  const [items, setItems] = useState<Application[] | null>(null)
  const [mode, setMode] = useState('login')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [name, setName] = useState('')
  const [error, setError] = useState('')
  const [submitting, setSubmitting] = useState(false)

  useEffect(() => {
    if (!authAllowed || !sessionStorage.getItem(tokenKey)) return
    const controller = new AbortController()
    void session(controller.signal).then(result => {
      if (!controller.signal.aborted) setUser(result)
    }).catch(err => {
      if (controller.signal.aborted) return
      if (err instanceof ApiError && err.status === 401) sessionStorage.removeItem(tokenKey)
      else setError('Не удалось загрузить кабинет. Обновите страницу.')
    }).finally(() => {
      if (!controller.signal.aborted) setRestoring(false)
    })
    return () => controller.abort()
  }, [])

  useEffect(() => {
    if (user?.role !== 'Client') return
    const controller = new AbortController()
    void apiRequest<Application[]>('/api/applications/mine', { signal: controller.signal }).then(result => {
      if (!controller.signal.aborted) setItems(result)
    }).catch(err => {
      if (controller.signal.aborted) return
      if (err instanceof ApiError && err.status === 401) {
        sessionStorage.removeItem(tokenKey)
        setUser(null)
        setItems(null)
      } else setError('Не удалось загрузить заявки. Обновите страницу.')
    })
    return () => controller.abort()
  }, [user])

  const logout = () => {
    sessionStorage.removeItem(tokenKey)
    setUser(null)
    setItems(null)
    setError('')
    setPassword('')
  }

  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setError('')
    setSubmitting(true)
    try {
      const result = await authenticate(mode, email, password, name)
      setPassword('')
      setItems(null)
      setUser(result)
    } catch (err) {
      setError(err instanceof ApiError && err.status === 429 ? err.message : 'Не удалось войти. Проверьте данные. Пароль при регистрации должен содержать от 12 символов.')
    } finally { setSubmitting(false) }
  }

  if (!authAllowed) return <Navigate to="/" replace />
  if (user?.role === 'Admin' || user?.role === 'Manager') return <AdminPage user={user} onLogout={logout} />

  return <section className="container py-5" aria-busy={restoring}>
    <h1>Личный кабинет</h1>
    {error && <p role="alert">{error}</p>}
    {restoring ? <div className="account-placeholder" aria-hidden="true" /> : user ? <>
      <p>{user.displayName}</p>
      <p>Роль: клиент</p>
      <button className="btn btn-outline-dark" onClick={logout}>Выйти</button>
      <p><Link to="/request">Оставить заявку</Link></p>
      <h2>Мои заявки</h2>
      <div aria-busy={items === null && !error}>
        {items === null ? (!error && <div className="account-placeholder" aria-hidden="true" />)
          : items.length === 0 ? <p>У вас пока нет заявок.</p>
            : <ul>{items.map(x => <li key={x.id}>{x.eventDate} — {statuses[x.status] ?? x.status}</li>)}</ul>}
      </div>
    </> : <form className="request-form" style={{ maxWidth: 520 }} onSubmit={submit}>
      <h2>{mode === 'login' ? 'Вход' : 'Регистрация'}</h2>
      {mode === 'register' && <label className="d-block">Имя<input className="form-control" required maxLength={120} value={name} onChange={e => setName(e.target.value)} /></label>}
      <label className="d-block">Email<input className="form-control" type="email" required autoComplete="username" value={email} onChange={e => setEmail(e.target.value)} /></label>
      <label className="d-block">Пароль<input className="form-control" type="password" required minLength={mode === 'register' ? 12 : 8} maxLength={128} autoComplete={mode === 'register' ? 'new-password' : 'current-password'} value={password} onChange={e => setPassword(e.target.value)} /></label>
      <PrivacyConsent key={mode} />
      <button className="btn btn-dark mt-3" disabled={submitting}>{mode === 'login' ? 'Войти' : 'Зарегистрироваться'}</button>
      <button className="btn btn-link" type="button" disabled={submitting} onClick={() => setMode(mode === 'login' ? 'register' : 'login')}>{mode === 'login' ? 'Создать аккаунт' : 'Уже есть аккаунт'}</button>
    </form>}
  </section>
}

