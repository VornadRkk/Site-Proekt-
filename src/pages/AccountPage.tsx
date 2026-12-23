import { FormEvent, useEffect, useRef, useState } from 'react'
import { Navigate } from 'react-router-dom'
import { authAllowed, authenticate, session, tokenKey, type Session } from '../api/auth'
import PrivacyConsent from '../components/PrivacyConsent'
import Layout from '../components/Layout'
import { apiRequest, ApiError } from '../api/client'
import AdminPage from './AdminPage'
import { RequestForm } from './RequestPage'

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
  const [requestOpen, setRequestOpen] = useState(false)
  const [applicationsRevision, setApplicationsRevision] = useState(0)
  const requestDialog = useRef<HTMLDialogElement>(null)
  const requestButton = useRef<HTMLButtonElement>(null)

  useEffect(() => {
    if (requestOpen) requestDialog.current?.showModal()
  }, [requestOpen])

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
      if (!controller.signal.aborted) {
        setItems(result)
        setError('')
      }
    }).catch(err => {
      if (controller.signal.aborted) return
      if (err instanceof ApiError && err.status === 401) {
        sessionStorage.removeItem(tokenKey)
        setUser(null)
        setItems(null)
        setRequestOpen(false)
      } else setError('Не удалось загрузить заявки. Обновите страницу.')
    })
    return () => controller.abort()
  }, [user, applicationsRevision])

  const logout = () => {
    sessionStorage.removeItem(tokenKey)
    setUser(null)
    setItems(null)
    setError('')
    setPassword('')
    setRequestOpen(false)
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
      if (err instanceof ApiError && err.status === 429) setError(err.message)
      else if (mode === 'login') {
        setError(err instanceof ApiError && (err.status === 400 || err.status === 401)
          ? 'Неверный логин или пароль.'
          : 'Не удалось войти. Попробуйте ещё раз.')
      } else {
        setError('Не удалось зарегистрироваться. Проверьте введённые данные.')
      }
    } finally { setSubmitting(false) }
  }

  if (!authAllowed) return <Navigate to="/" replace />
  return <Layout onLogout={user ? logout : undefined}>
    {user?.role === 'Admin' || user?.role === 'Manager' ? <AdminPage user={user} /> : <section className="container py-5" aria-busy={restoring}>
    {user ? <div className="row g-4 align-items-start">
      <div className="col-md-5 account-profile">
        <h1>Личный кабинет</h1>
        <p className="account-name">{user.displayName}</p>
      </div>
      <section className="col-md-7" aria-labelledby="my-applications-title">
        <div className="account-applications">
          <h2 id="my-applications-title">Мои заявки</h2>
          {error && <p role="alert" className="text-danger">{error}</p>}
          <div aria-busy={items === null && !error}>
            {items === null ? (!error && <div className="account-placeholder" aria-hidden="true" />)
              : items.length === 0 ? <p>У вас пока нет заявок.</p>
                : <ul className="list-group list-group-flush mb-3">{items.map(x => <li className="list-group-item account-application-item" key={x.id}>{x.eventDate} — {statuses[x.status] ?? x.status}</li>)}</ul>}
          </div>
          <button ref={requestButton} type="button" className="account-new-request" onClick={() => setRequestOpen(true)}>
            <span aria-hidden="true">+</span> Сделать заявку
          </button>
        </div>
      </section>
      {requestOpen && <dialog ref={requestDialog} className="account-request-dialog" aria-labelledby="request-dialog-title" onClose={() => {
        setRequestOpen(false)
        requestButton.current?.focus()
      }}>
        <div className="account-dialog-header">
          <h2 id="request-dialog-title">Новая заявка</h2>
          <button type="button" className="btn-close" aria-label="Закрыть окно заявки" onClick={() => requestDialog.current?.close()} />
        </div>
        <RequestForm embedded onSubmitted={() => setApplicationsRevision(value => value + 1)} />
      </dialog>}
    </div> : <>
    <h1>Личный кабинет</h1>
    {restoring ? <div className="account-placeholder" aria-hidden="true" /> : <form className="request-form account-auth-form" onSubmit={submit}>
      <h2>{mode === 'login' ? 'Вход' : 'Регистрация'}</h2>
      {mode === 'register' && <label className="d-block">Имя<input className="form-control" required maxLength={120} value={name} onChange={e => setName(e.target.value)} /></label>}
      <label className="d-block">Email<input className="form-control" type="email" required autoComplete="username" value={email} onChange={e => setEmail(e.target.value)} /></label>
      <label className="d-block">Пароль<input className="form-control" type="password" required minLength={mode === 'register' ? 12 : undefined} maxLength={128} autoComplete={mode === 'register' ? 'new-password' : 'current-password'} value={password} onChange={e => setPassword(e.target.value)} /></label>
      <PrivacyConsent key={mode} />
      <button className="btn btn-dark mt-3 w-100" disabled={submitting}>{mode === 'login' ? 'Войти' : 'Зарегистрироваться'}</button>
      {error && <p role="alert" className="account-auth-error">{error}</p>}
      <button className="btn btn-link d-block mx-auto mt-2" type="button" disabled={submitting} onClick={() => {
        setError('')
        setMode(mode === 'login' ? 'register' : 'login')
      }}>{mode === 'login' ? 'Создать аккаунт' : 'Уже есть аккаунт'}</button>
    </form>}</>}
  </section>}
  </Layout>
}

