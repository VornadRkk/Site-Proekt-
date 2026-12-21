import PrivacyConsent from '../components/PrivacyConsent'
import type { Session } from '../api/auth'
import { apiRequest } from '../api/client'
import { FormEvent, useCallback, useEffect, useState } from 'react'

type Service = { id: string; name: string; shortDescription: string; priceFrom: number; category: string; isActive: boolean; displayOrder: number }
type PortfolioItem = { id: string; title: string; type: string; description: string; imageUrl?: string; displayOrder: number; isPublished: boolean }
type Application = { id: string; clientName: string; phone: string; email: string; eventType: string; eventDate: string; guestCount: number; status: string }


export default function AdminPage({ user, onLogout }: { user: Session; onLogout: () => void }) {
  const isAdmin = user.role === 'Admin'
  const [services, setServices] = useState<Service[]>([])
  const [portfolio, setPortfolio] = useState<PortfolioItem[]>([])
  const [applications, setApplications] = useState<Application[]>([])
  const [message, setMessage] = useState('')
  const [serviceName, setServiceName] = useState('')
  const [serviceDescription, setServiceDescription] = useState('')
  const [servicePrice, setServicePrice] = useState('')
  const [portfolioTitle, setPortfolioTitle] = useState('')
  const [portfolioType, setPortfolioType] = useState('')
  const [portfolioDescription, setPortfolioDescription] = useState('')

  const refresh = useCallback(async () => {
    try {
      const applicationData = await apiRequest<Application[]>('/api/applications')
      setApplications(applicationData)
      if (isAdmin) {
        const [serviceData, portfolioData] = await Promise.all([
          apiRequest<Service[]>('/api/services/admin'), apiRequest<PortfolioItem[]>('/api/portfolio/admin'),
        ])
        setServices(serviceData)
        setPortfolio(portfolioData)
      }
      setMessage('')
    } catch (error) {
      setMessage(error instanceof Error ? error.message : 'Не удалось загрузить данные.')
    }
  }, [isAdmin])
  useEffect(() => { void refresh() }, [refresh])

  const createService = async (event: FormEvent) => {
    event.preventDefault()
    try { await apiRequest('/api/services', { method: 'POST', body: JSON.stringify({ name: serviceName, shortDescription: serviceDescription, priceFrom: Number(servicePrice), category: 'celebration', isActive: true, displayOrder: services.length + 1 }) }); setServiceName(''); setServiceDescription(''); setServicePrice(''); await refresh() }
    catch (error) { setMessage(error instanceof Error ? error.message : 'Не удалось создать услугу.') }
  }
  const createPortfolio = async (event: FormEvent) => {
    event.preventDefault()
    try { await apiRequest('/api/portfolio', { method: 'POST', body: JSON.stringify({ title: portfolioTitle, type: portfolioType, description: portfolioDescription, displayOrder: portfolio.length + 1, isPublished: true }) }); setPortfolioTitle(''); setPortfolioType(''); setPortfolioDescription(''); await refresh() }
    catch (error) { setMessage(error instanceof Error ? error.message : 'Не удалось создать проект.') }
  }
  const editService = async (item: Service) => {
    const name = window.prompt('Название услуги', item.name); if (name === null) return
    const shortDescription = window.prompt('Краткое описание', item.shortDescription); if (shortDescription === null) return
    const price = window.prompt('Цена от', String(item.priceFrom)); if (price === null || !Number.isFinite(Number(price))) return
    try { await apiRequest(`/api/services/${item.id}`, { method: 'PUT', body: JSON.stringify({ name, shortDescription, priceFrom: Number(price), category: item.category, isActive: item.isActive, displayOrder: item.displayOrder }) }); await refresh() }
    catch (error) { setMessage(error instanceof Error ? error.message : 'Не удалось изменить услугу.') }
  }
  const editPortfolio = async (item: PortfolioItem) => {
    const title = window.prompt('Название проекта', item.title); if (title === null) return
    const type = window.prompt('Тип мероприятия', item.type); if (type === null) return
    const description = window.prompt('Описание', item.description); if (description === null) return
    try { await apiRequest(`/api/portfolio/${item.id}`, { method: 'PUT', body: JSON.stringify({ title, type, description, imageUrl: item.imageUrl, displayOrder: item.displayOrder, isPublished: item.isPublished }) }); await refresh() }
    catch (error) { setMessage(error instanceof Error ? error.message : 'Не удалось изменить проект.') }
  }
  const remove = async (path: string) => { try { await apiRequest(path, { method: 'DELETE' }); await refresh() } catch (error) { setMessage(error instanceof Error ? error.message : 'Не удалось выполнить операцию.') } }

  return <section className="section-padding"><div className="container">
    <div className="d-flex justify-content-between align-items-center mb-4">
      <div><span className="eyebrow">{user.displayName} · {isAdmin ? 'Администратор' : 'Менеджер'}</span><h1 className="display-title mt-2">{isAdmin ? 'Администрирование' : 'Кабинет менеджера'}</h1></div>
      <button className="btn btn-outline-dark rounded-pill" onClick={onLogout}>Выйти</button>
    </div>
    {message && <div role="alert" className="alert alert-warning">{message}</div>}
    {isAdmin && <>
    <section className="mb-5"><h2>Услуги</h2><form className="row g-2 mb-3" onSubmit={createService}><div className="col-md-3"><input className="form-control" placeholder="Название" required value={serviceName} onChange={(event) => setServiceName(event.target.value)} /></div><div className="col-md-5"><input className="form-control" placeholder="Краткое описание" required value={serviceDescription} onChange={(event) => setServiceDescription(event.target.value)} /></div><div className="col-md-2"><input className="form-control" type="number" min="0" placeholder="Цена от" required value={servicePrice} onChange={(event) => setServicePrice(event.target.value)} /></div><div className="col-12"><PrivacyConsent /></div><div className="col-md-2"><button className="btn btn-dark w-100">Добавить</button></div></form><ul className="list-group">{services.map((item) => <li className="list-group-item d-flex justify-content-between" key={item.id}><span>{item.name}{!item.isActive && ' (скрыта)'}</span><span className="d-flex gap-2"><button className="btn btn-sm btn-outline-secondary" onClick={() => void editService(item)}>Изменить</button><button className="btn btn-sm btn-outline-danger" onClick={() => void remove(`/api/services/${item.id}`)}>{item.isActive ? 'Скрыть' : 'Удалить'}</button></span></li>)}</ul></section>
    <section className="mb-5"><h2>Портфолио</h2><form className="row g-2 mb-3" onSubmit={createPortfolio}><div className="col-md-3"><input className="form-control" placeholder="Название проекта" required value={portfolioTitle} onChange={(event) => setPortfolioTitle(event.target.value)} /></div><div className="col-md-3"><input className="form-control" placeholder="Тип мероприятия" required value={portfolioType} onChange={(event) => setPortfolioType(event.target.value)} /></div><div className="col-md-4"><input className="form-control" placeholder="Описание" required value={portfolioDescription} onChange={(event) => setPortfolioDescription(event.target.value)} /></div><div className="col-12"><PrivacyConsent /></div><div className="col-md-2"><button className="btn btn-dark w-100">Добавить</button></div></form><ul className="list-group">{portfolio.map((item) => <li className="list-group-item d-flex justify-content-between" key={item.id}><span>{item.title}{!item.isPublished && ' (снята с публикации)'}</span><span className="d-flex gap-2"><button className="btn btn-sm btn-outline-secondary" onClick={() => void editPortfolio(item)}>Изменить</button><button className="btn btn-sm btn-outline-danger" onClick={() => void remove(`/api/portfolio/${item.id}`)}>Скрыть</button></span></li>)}</ul></section>
    </>}
    <section><h2>Заявки</h2><div className="table-responsive"><table className="table"><thead><tr><th>Клиент</th><th>Контакты</th><th>Дата</th><th>Гостей</th><th>Статус</th>{isAdmin && <th>Действие</th>}</tr></thead><tbody>{applications.map((item) => <tr key={item.id}><td>{item.clientName}</td><td>{item.phone}<br />{item.email}</td><td>{item.eventDate}</td><td>{item.guestCount}</td><td><select className="form-select" value={item.status} onChange={async (event) => { try { await apiRequest(`/api/applications/${item.id}/status`, { method: 'PATCH', body: JSON.stringify({ status: event.target.value }) }); await refresh() } catch (error) { setMessage(error instanceof Error ? error.message : 'Не удалось изменить статус.') } }}><option value="new">Новая</option><option value="inProgress">В работе</option><option value="completed">Завершена</option><option value="rejected">Отклонена</option></select></td>{isAdmin && <td><button className="btn btn-sm btn-outline-danger" onClick={() => { if (window.confirm('Удалить эту заявку безвозвратно?')) void remove(`/api/applications/${item.id}`) }}>Удалить</button></td>}</tr>)}</tbody></table></div></section>
  </div></section>
}
