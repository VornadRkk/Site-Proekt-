import { FormEvent, useEffect, useState } from 'react'
import { Link, Navigate } from 'react-router-dom'
import { authAllowed, authenticate, session, tokenKey, type Session } from '../api/auth'
import PrivacyConsent from '../components/PrivacyConsent'
import { apiRequest, ApiError } from '../api/client'
import AdminPage from './AdminPage'
type Application = { id: string; eventDate: string; status: string }
export default function AccountPage() {
 const [user,setUser]=useState<Session|null>(null), [loading,setLoading]=useState(true), [items,setItems]=useState<Application[]>([])
 const [mode,setMode]=useState('login'),[email,setEmail]=useState(''),[password,setPassword]=useState(''),[name,setName]=useState(''),[error,setError]=useState('')
 const load=async(u: Session)=>{setUser(u); if(u.role==='Client') setItems(await apiRequest<Application[]>('/api/applications/mine'))}
 useEffect(()=>{if (!authAllowed || !sessionStorage.getItem(tokenKey)) {setLoading(false);return} void session().then(load).catch(err=>{if(err instanceof ApiError && err.status===401){sessionStorage.removeItem(tokenKey);setUser(null)}else setError('Не удалось загрузить кабинет. Обновите страницу.')} ).finally(()=>setLoading(false))},[])
 const [submitting,setSubmitting]=useState(false)
 const logout=()=>{sessionStorage.removeItem(tokenKey);setUser(null);setItems([]);setError('');setPassword('')}
 const submit=async(e:FormEvent)=>{e.preventDefault();setError('');setSubmitting(true);try{const u=await authenticate(mode,email,password,name);setPassword('');await load(u)}catch(err){setError(err instanceof ApiError && err.status===429 ? err.message : 'Не удалось войти или загрузить кабинет. Проверьте данные; пароль при регистрации — от 12 символов.')}finally{setSubmitting(false)}}
 if (!authAllowed) return <Navigate to="/" replace />
 if(loading)return <div className="container py-5" role="status">Проверяем сессию…</div>
 if(user?.role==='Admin'||user?.role==='Manager') return <AdminPage user={user} onLogout={logout} />
 return <section className="container py-5"><h1>Личный кабинет</h1>{error&&<p role="alert">{error}</p>}{user?<><p>{user.displayName}</p><p>Роль: клиент</p><button className="btn btn-outline-dark" onClick={logout}>Выйти</button><p><Link to="/request">Оставить заявку</Link></p><h2>Мои заявки</h2>{items.length===0?<p>У вас пока нет заявок.</p>:<ul>{items.map(x=><li key={x.id}>{x.eventDate} — {({new:'Новая',inProgress:'В работе',completed:'Завершена',rejected:'Отклонена'} as Record<string,string>)[x.status]??x.status}</li>)}</ul>}</>:<form className="request-form" style={{maxWidth:520}} onSubmit={submit}><h2>{mode==='login'?'Вход':'Регистрация'}</h2>{mode==='register'&&<label className="d-block">Имя<input className="form-control" required maxLength={120} value={name} onChange={e=>setName(e.target.value)}/></label>}<label className="d-block">Email<input className="form-control" type="email" required autoComplete="username" value={email} onChange={e=>setEmail(e.target.value)}/></label><label className="d-block">Пароль<input className="form-control" type="password" required minLength={mode==='register'?12:8} maxLength={128} autoComplete={mode==='register'?'new-password':'current-password'} value={password} onChange={e=>setPassword(e.target.value)}/></label><PrivacyConsent key={mode} /><button className="btn btn-dark mt-3" disabled={submitting}>{mode==='login'?'Войти':'Зарегистрироваться'}</button><button className="btn btn-link" type="button" disabled={submitting} onClick={()=>setMode(mode==='login'?'register':'login')}>{mode==='login'?'Создать аккаунт':'Уже есть аккаунт'}</button></form>}</section>
}

